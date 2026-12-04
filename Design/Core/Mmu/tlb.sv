// =============================================================================
// tlb.sv
// -----------------------------------------------------------------------------
// Fully associative translation lookaside buffer for Sv32 / Sv39 / Sv48 / Sv57
// with the per-access permission check. Two instances: ITLB in fetch_stage,
// DTLB in memory_stage.
//
// Responsibilities:
//   - Combinational lookup of the VPN; a superpage entry of level L ignores the
//     low L*VPN_IDX_W VPN bits and passes them through to the PA (Priv §12.3.2
//     step 10)
//   - ASID tag and global (G) bit: hit = Valid && (G || Asid == SatpAsid) && VPN
//   - Permission / U / A / D check (Priv §12.3.2 steps 6, 8, 9; Svade) on a hit
//   - Non-canonical VA detection on RV64 (Priv §12.4)
//   - Refill from the PTW into a round-robin slot
//   - Selective flush, SFENCE.VMA semantics (Priv §12.2.1): by VA and/or ASID;
//     an ASID flush never touches global entries
//
// Entry: {Valid, Level, Global, Asid, VPN, PPN, D, A, U, X, W, R}.
// =============================================================================
import shared_pkg::*;

module tlb
#(
    parameter int DATA_WIDTH = 32,
    parameter int ENTRIES    = 8,
    parameter int VPN_W      = 20,                  // widest VPN: 20 (Sv32) / 45 (Sv57)
    parameter int VPN_IDX_W  = 10,                  // VPN bits per level: 10 (Sv32) / 9 (Sv39, Sv48, Sv57)
    parameter int PPN_W      = 22,                  // PTE PPN bits: 22 / 44
    parameter int ASID_W     = 9                    // ASIDMAX: 9 / 16
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input                               clk,
    input                               rst,

    // ── Lookup (combinational) ────────────────────────────────────────────────
    input  logic       [DATA_WIDTH-1:0] VAddr,        // lookup address
    input  logic                        IsFetch,      // instruction fetch
    input  logic                        IsStore,      // store, SC or AMO; load when both are low
    input  priv_mode_t                  Mode,         // effective mode of the access
    input  logic                        Sum,          // mstatus.SUM
    input  logic                        Mxr,          // mstatus.MXR
    input  vm_mode_t                    SatpMode,     // translation mode (selects the canonical VA width)
    input  logic       [ASID_W-1:0]     SatpAsid,     // current ASID
    output logic                        TLBHit,
    output logic       [PPN_W+11:0]     PAddr,        // superpage keeps the low VPN bits
    output logic                        PageFault,    // permission/U/A/D fault, 0 on a miss
    output logic                        VAFault,      // non-canonical VA (RV64 only, 0 on RV32)

    // ── Refill from the PTW ───────────────────────────────────────────────────
    input  logic                        RefillEn,
    input  logic       [VPN_W-1:0]      RefillVPN,
    input  logic       [PPN_W-1:0]      RefillPPN,
    input  logic       [2:0]            RefillLevel,  // 0 = 4 KiB ... 4 = 256 TiB
    input  logic       [6:0]            RefillFlags,  // {G, D, A, U, X, W, R}
    input  logic       [ASID_W-1:0]     RefillAsid,

    // ── Maintenance (SFENCE.VMA, Priv §12.2.1) ────────────────────────────────
    input  logic                        FlushEn,      // wins over a refill in the same cycle
    input  logic                        FlushAnyVA,   // rs1 value == 0: every address
    input  logic                        FlushAnyAsid, // rs2 value == 0: every ASID, global included
    input  logic       [VPN_W-1:0]      FlushVPN,     // rs1 value >> 12 (low 12 bits and bits above the VPN are never read)
    input  logic       [ASID_W-1:0]     FlushAsid     // rs2 value
);

    localparam int PA_W   = PPN_W + 12;             // translated PA: 34 / 56
    localparam int IDX_W  = $clog2(ENTRIES);
    localparam int LEVELS = VPN_W / VPN_IDX_W;      // Sv32: 2, Sv57: 5

    // VPN bits below the superpage boundary of a level (Priv §12.3.2 step 10)
    function automatic logic [VPN_W-1:0] level_mask (logic [2:0] level);
        return (VPN_W'(1) << (int'(level) * VPN_IDX_W)) - VPN_W'(1);
    endfunction

    // ─── Entry storage ────────────────────────────────────────────────────────
    logic [ENTRIES-1:0]             Valid;
    logic [ENTRIES-1:0][2:0]        Level;
    logic [ENTRIES-1:0]             Global;
    logic [ENTRIES-1:0][ASID_W-1:0] Asid;
    logic [ENTRIES-1:0][VPN_W-1:0]  VPN;
    logic [ENTRIES-1:0][PPN_W-1:0]  PPN;
    logic [ENTRIES-1:0][5:0]        Flags;          // {D, A, U, X, W, R}
    logic [IDX_W-1:0]               Ptr;            // next slot to replace

    // ─── Refill flags, split once ─────────────────────────────────────────────
    logic RefillGlobal, RefillD, RefillA, RefillU, RefillX, RefillW, RefillR;

    always_comb
    begin
        RefillGlobal = RefillFlags[6];
        RefillD      = RefillFlags[5];
        RefillA      = RefillFlags[4];
        RefillU      = RefillFlags[3];
        RefillX      = RefillFlags[2];
        RefillW      = RefillFlags[1];
        RefillR      = RefillFlags[0];
    end

    // ─── Virtual address fields (Priv §12.3.1, §12.4.1), split once ───────────
    // VPN[i] is level i of the page number; the stored entry VPN is read through the same view.
    logic [LEVELS-1:0][VPN_IDX_W-1:0]              LookupVPN; // RV64 Sv39/48: high VPN levels are sign copies, a full compare is exact for canonical VAs
    logic [LEVELS-1:0][VPN_IDX_W-1:0]              FlushVPNLvl;
    logic [ENTRIES-1:0][LEVELS-1:0][VPN_IDX_W-1:0] EntryVPN;
    logic [11:0]                                   PageOffset;

    always_comb
    begin
        PageOffset = VAddr[11:0];
        for (int l = 0; l < LEVELS; l++)
        begin
            LookupVPN[l]   = VAddr[12 + l * VPN_IDX_W +: VPN_IDX_W];
            FlushVPNLvl[l] = FlushVPN[l * VPN_IDX_W +: VPN_IDX_W];
        end
        EntryVPN = VPN; // Stores all VPN levels that were added in refills for easier comparison and slicing (Contains VPN[0] = level 0, VPN[1] = level 1, etc.)
    end

    // ─── Lookup ───────────────────────────────────────────────────────────────
    logic [ENTRIES-1:0]    VpnHit;                // VPN matches at every level the entry's superpage level keeps
    logic [ENTRIES-1:0]    FlushVpnHit;
    logic [ENTRIES-1:0]    HitVec;
    logic [ENTRIES-1:0]    FlushHit;              // entries the SFENCE.VMA removes
    logic [IDX_W-1:0]      HitIdx;                // lowest hitting entry
    logic [5:0]            HitFlags;
    logic                  FlagD, FlagA, FlagU, FlagX, FlagW, FlagR;
    logic                  UFault, PermFault, AdFault;
    logic [PPN_W-1:0]      PPNMask;
    logic [DATA_WIDTH-1:0] VaTop;                 // VAddr >>> (va_bits - 1): all-equal top bits give 0 or -1

    always_comb
    begin
        VpnHit      = '1;
        FlushVpnHit = '1;
        for (int i = 0; i < ENTRIES; i++)
        begin
            for (int l = 0; l < LEVELS; l++)
            begin
                // levels below the entry's leaf level are ignored (Priv §12.3.2 step 10)
                if (l >= int'(Level[i]))
                begin
                    if (EntryVPN[i][l] != LookupVPN[l])
                        VpnHit[i] = 1'b0;
                    if (EntryVPN[i][l] != FlushVPNLvl[l])
                        FlushVpnHit[i] = 1'b0;
                end
            end
        end

        HitVec   = '0;
        FlushHit = '0;
        HitIdx   = '0;
        for (int i = 0; i < ENTRIES; i++)
        begin
            HitVec[i]   = Valid[i] && (Global[i] || (Asid[i] == SatpAsid)) && VpnHit[i];
            FlushHit[i] = FlushEn && (FlushAnyVA || FlushVpnHit[i]) &&
                          (FlushAnyAsid || (!Global[i] && (Asid[i] == FlushAsid)));
        end
        for (int i = ENTRIES-1; i >= 0; i--)
        begin
            if (HitVec[i])
                HitIdx = IDX_W'(i);
        end
        TLBHit   = |HitVec;
        HitFlags = Flags[HitIdx];
        {FlagD, FlagA, FlagU, FlagX, FlagW, FlagR} = HitFlags;

        PPNMask = PPN_W'(level_mask(Level[HitIdx]));
        PAddr   = {(PPN[HitIdx] & ~PPNMask) | (PPN_W'(LookupVPN) & PPNMask), PageOffset};

        if (Mode == UserMode)
            UFault = !FlagU; // Data doesn't belong to user
        else
            UFault = FlagU && (IsFetch || !Sum); // Supervisor mode cannot execute instructions from user pages
        if (IsFetch)
            PermFault = !FlagX; // Instruction fetch from a non-executable page Permission fault
        else if (IsStore)
            PermFault = !FlagW; // Store to a non-writable page Permission fault
        else
            PermFault = !(FlagR || (Mxr && FlagX));
        AdFault = !FlagA || (IsStore && !FlagD);                                     // Svade

        PageFault = TLBHit && (UFault || PermFault || AdFault);

        // VA bits [63:va_bits-1] must be copies of bit va_bits-1 (Priv §12.4)
        VaTop   = DATA_WIDTH'($signed(VAddr) >>> (12 + vm_levels(SatpMode) * VPN_IDX_W - 1));
        VAFault = (DATA_WIDTH == 64) && (SatpMode != Bare) && (VaTop != '0) && (VaTop != '1);
    end

    // ─── Refill and flush: control state (reset) ──────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            Valid <= '0;
            Ptr   <= '0;
        end
        else if (FlushEn)
        begin
            Valid <= Valid & ~FlushHit;
        end
        else if (RefillEn)
        begin
            Valid[Ptr] <= 1'b1;
            Ptr        <= Ptr + 1'b1;
        end
    end

    // ─── Refill: entry payload (no reset, read only behind Valid) ─────────────
    always_ff @(posedge clk)
    begin
        if (RefillEn && !FlushEn)
        begin
            Level[Ptr]  <= RefillLevel;
            Global[Ptr] <= RefillGlobal;
            Asid[Ptr]   <= RefillAsid;
            VPN[Ptr]    <= RefillVPN;
            PPN[Ptr]    <= RefillPPN;
            Flags[Ptr]  <= {RefillD, RefillA, RefillU, RefillX, RefillW, RefillR};
        end
    end

endmodule

// =============================================================================
// tlb.sv
// -----------------------------------------------------------------------------
// Fully associative Sv32 translation lookaside buffer cache with the per-access permission
// check. Two instances later: ITLB in fetch_stage, DTLB in memory_stage.
//
// Responsibilities:
//   - Combinational lookup of VAddr[31:12]; megapages (4 MiB) match VPN[1] only
//   - Permission / U / A / D check (Priv §12.3.2 steps 6, 8, 9; Svade) on a hit
//   - Refill from the PTW into a round-robin slot
//   - FlushAll (SFENCE.VMA or satp write) invalidates every entry
//
// Entry: {Valid, VPN[19:0], Mega, PPN[21:0], D, A, U, X, W, R}. No ASID, no G.
// =============================================================================
import shared_pkg::*;

module tlb
#(
    parameter int DATA_WIDTH = 32,
    parameter int ENTRIES    = 8
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ── Lookup (combinational) ────────────────────────────────────────────────
    input  logic [DATA_WIDTH-1:0] VAddr,        // lookup address (bits 31:12 used)
    input  logic                  IsFetch,      // instruction fetch
    input  logic                  IsStore,      // store, SC or AMO; load when both are low
    input  priv_mode_t            Mode,         // effective mode of the access
    input  logic                  Sum,          // mstatus.SUM
    input  logic                  Mxr,          // mstatus.MXR
    output logic                  TLBHit,
    output logic [33:0]           PAddr,        // {PPN, VAddr[11:0]}; megapage keeps VAddr[21:12]
    output logic                  PageFault,    // permission/U/A/D fault, 0 on a miss

    // ── Refill from the PTW ───────────────────────────────────────────────────
    input  logic                  RefillEn,
    input  logic [19:0]           RefillVPN,
    input  logic [21:0]           RefillPPN,
    input  logic                  RefillMega,
    input  logic [5:0]            RefillFlags,  // {D, A, U, X, W, R}

    // ── Maintenance ───────────────────────────────────────────────────────────
    input  logic                  FlushAll      // wins over a refill in the same cycle
);

    localparam int IDX_W = $clog2(ENTRIES);

    // ─── Entry storage ────────────────────────────────────────────────────────
    logic [ENTRIES-1:0]            Valid;
    logic [ENTRIES-1:0]            Mega;
    logic [ENTRIES-1:0][19:0]      VPN; // One single vector for the whole VPN, not two separate vectors for VPN[1] and VPN[0]
    logic [ENTRIES-1:0][21:0]      PPN;
    logic [ENTRIES-1:0][5:0]       Flags;       // {D, A, U, X, W, R}
    logic [IDX_W-1:0]              Ptr;         // next slot to replace

    // ─── Lookup ───────────────────────────────────────────────────────────────
    logic [ENTRIES-1:0] HitVec;
    logic [IDX_W-1:0]   HitIdx;                 // lowest hitting entry
    logic [5:0]         HitFlags;
    logic               FlagD, FlagA, FlagU, FlagX, FlagW, FlagR;
    logic               UFault, PermFault, AdFault;

    always_comb
    begin
        HitVec = '0;
        HitIdx = '0;
        for (int i = 0; i < ENTRIES; i++)
        begin
            HitVec[i] = Valid[i] && (VPN[i][19:10] == VAddr[31:22]) &&
                        (Mega[i] || (VPN[i][9:0] == VAddr[21:12]));
        end
        for (int i = ENTRIES-1; i >= 0; i--)
        begin
            if (HitVec[i])
                HitIdx = IDX_W'(i);
        end
        TLBHit   = |HitVec;
        HitFlags = Flags[HitIdx];
        {FlagD, FlagA, FlagU, FlagX, FlagW, FlagR} = HitFlags;

        if (Mega[HitIdx])
            PAddr = {PPN[HitIdx][21:10], VAddr[21:12], VAddr[11:0]};
        else
            PAddr = {PPN[HitIdx], VAddr[11:0]};

        UFault    = (Mode == UserMode) ? !FlagU : (FlagU && (IsFetch || !Sum));      // Spike mmu.cc:773
        PermFault = IsFetch ? !FlagX : (IsStore ? !FlagW : !(FlagR || (Mxr && FlagX))); // mmu.cc:794-796
        AdFault   = !FlagA || (IsStore && !FlagD);                                   // Svade, mmu.cc:801-807
        PageFault = TLBHit && (UFault || PermFault || AdFault);
    end

    // ─── Refill and flush: control state (reset) ──────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            Valid <= '0;
            Ptr   <= '0;
        end
        else if (FlushAll)
        begin
            Valid <= '0;
        end
        else if (RefillEn)
        begin
            Valid[Ptr] <= 1'b1;
            Ptr        <= Ptr + 1'b1;                   // ponytail: wraps only if ENTRIES is a power of two
        end
    end

    // ─── Refill: entry payload (no reset, read only behind Valid) ─────────────
    always_ff @(posedge clk)
    begin
        if (RefillEn && !FlushAll)
        begin
            Mega[Ptr]  <= RefillMega;
            VPN[Ptr]   <= RefillVPN;
            PPN[Ptr]   <= RefillPPN;
            Flags[Ptr] <= RefillFlags;
        end
    end

endmodule

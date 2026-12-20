import shared_pkg::*;

// Instantiated in fetch_stage as ITLB, in memory_stage as DTLB and in tlb_top as DUT.
module tlb
#(
    parameter int DATA_WIDTH = 32,
    parameter int ENTRIES    = 8,
    parameter int VPN_W      = 20,
    parameter int VPN_IDX_W  = 10,
    parameter int PPN_W      = 22,
    parameter int ASID_W     = 9
)
(
    input clk,
    input rst,

    input  logic [DATA_WIDTH-1:0] VAddr,
    input  logic                  IsFetch,
    input  logic                  IsStore,
    input  priv_mode_t            Mode,
    input  logic                  Sum,
    input  logic                  Mxr,
    input  vm_mode_t              SatpMode,
    input  logic [ASID_W-1:0] SatpAsid,
    output logic                  TLBHit,
    output logic [PPN_W+11:0]   PAddr,
    output logic                  PageFault,
    output logic                  VAFault,

    input  logic                  RefillEn,
    input  logic [VPN_W-1:0]  RefillVPN,
    input  logic [PPN_W-1:0]  RefillPPN,
    input  logic [2:0]            RefillLevel,
    input  logic [6:0]            RefillFlags,
    input  logic [ASID_W-1:0] RefillAsid,

    input  logic                  FlushEn,
    input  logic                  FlushAnyVA,
    input  logic                  FlushAnyAsid,
    input  logic [VPN_W-1:0]  FlushVPN,
    input  logic [ASID_W-1:0] FlushAsid
);

    localparam int IDX_W     = $clog2(ENTRIES);
    localparam int LEVELS    = VPN_W / VPN_IDX_W;

    // VPN bits below the superpage boundary of a level.
    function automatic logic [VPN_W-1:0] level_mask (logic [2:0] level);
        return (VPN_W'(1) << (int'(level) * VPN_IDX_W)) - VPN_W'(1);
    endfunction

    logic [ENTRIES-1:0]                 Valid;
    logic [ENTRIES-1:0][2:0]            Level;
    logic [ENTRIES-1:0]                 Global;
    logic [ENTRIES-1:0][ASID_W-1:0] Asid;
    logic [ENTRIES-1:0][VPN_W-1:0]  VPN;
    logic [ENTRIES-1:0][PPN_W-1:0]  PPN;
    logic [ENTRIES-1:0][5:0]            Flags;
    logic [IDX_W-1:0]                   Ptr;

    logic RefillGlobal, RefillD, RefillA, RefillU, RefillX, RefillW, RefillR;

    // Splits RefillFlags into the global, D, A, U, X, W and R bits.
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

    logic [LEVELS-1:0][VPN_IDX_W-1:0]             LookupVPN;
    logic [LEVELS-1:0][VPN_IDX_W-1:0]             FlushVPNLvl;
    logic [ENTRIES-1:0][LEVELS-1:0][VPN_IDX_W-1:0] EntryVPN;
    logic [11:0]                                  PageOffset;

    // Splits the lookup and flush addresses into per-level VPN fields and the page offset.
    always_comb
    begin
        PageOffset = VAddr[11:0];
        for (int l = 0; l < LEVELS; l++)
        begin
            LookupVPN[l]   = VAddr[12 + l * VPN_IDX_W +: VPN_IDX_W];
            FlushVPNLvl[l] = FlushVPN[l * VPN_IDX_W +: VPN_IDX_W];
        end
        EntryVPN = VPN;
    end

    logic [ENTRIES-1:0]   VpnHit;
    logic [ENTRIES-1:0]   FlushVpnHit;
    logic [ENTRIES-1:0]   HitVec;
    logic [ENTRIES-1:0]   FlushHit;
    logic [IDX_W-1:0]     HitIdx;
    logic [5:0]           HitFlags;
    logic                 FlagD, FlagA, FlagU, FlagX, FlagW, FlagR;
    logic                 UFault, PermFault, AdFault;
    logic [PPN_W-1:0] PPNMask;
    logic [DATA_WIDTH-1:0] VaTop;

    // Compares VPN, ASID and global bit of every entry with the lookup and the flush request and selects the hit entry.
    always_comb
    begin
        VpnHit      = '1;
        FlushVpnHit = '1;
        for (int i = 0; i < ENTRIES; i++)
        begin
            for (int l = 0; l < LEVELS; l++)
            begin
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
            UFault = !FlagU;
        else
            UFault = FlagU && (IsFetch || !Sum);
        if (IsFetch)
            PermFault = !FlagX;
        else if (IsStore)
            PermFault = !FlagW;
        else
            PermFault = !(FlagR || (Mxr && FlagX));
        AdFault = !FlagA || (IsStore && !FlagD);

        PageFault = TLBHit && (UFault || PermFault || AdFault);

        VaTop   = DATA_WIDTH'($signed(VAddr) >>> (12 + vm_levels(SatpMode) * VPN_IDX_W - 1));
        VAFault = (DATA_WIDTH == 64) && (SatpMode != Bare) && (VaTop != '0) && (VaTop != '1);
    end

    // Registers the entry valid bits and the flush and refill control state.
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

    // Writes the refill payload of the selected entry without reset, read only behind Valid.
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

import shared_pkg::*;

// Instantiated in memory_stage as PTW and in ptw_top as DUT.
module ptw
#(
    parameter int DATA_WIDTH = 32,
    parameter int VPN_W      = 20,
    parameter int VPN_IDX_W  = 10,
    parameter int PPN_W      = 22,
    parameter int ASID_W     = 9,
    parameter int PTE_OFF_W  = 2
)
(
    input logic clk,
    input logic rst,

    input  logic                     ReqI,
    input  logic                     ReqD,
    input  logic [DATA_WIDTH-1:0]    VAddrI,
    input  logic [DATA_WIDTH-1:0]    VAddrD,
    input  vm_mode_t                 SatpMode,
    input  logic [PPN_W-1:0]     SatpPpn,
    input  logic [ASID_W-1:0]    SatpAsid,

    output logic                     PtwReadEn,
    output logic [PPN_W+11:0]      PtwAddr,
    input  logic                     PtwAddrFault,
    input  logic                     PtwReadDone,
    input  logic [DATA_WIDTH-1:0]    PtwReadData,

    output logic                     RefillI,
    output logic                     RefillD,
    output logic [VPN_W-1:0]     RefillVPN,
    output logic [PPN_W-1:0]     RefillPPN,
    output logic [2:0]               RefillLevel,
    output logic [6:0]               RefillFlags,
    output logic [ASID_W-1:0]    RefillAsid,

    output logic                     FaultI,
    output logic                     FaultAccI,
    output logic                     FaultD,
    output logic                     FaultAccD,
    input  logic                     FaultClearI,
    input  logic                     FaultClearD,

    output logic                     PTWBusy
);

    localparam int LEVELS    = VPN_W / VPN_IDX_W;

    ptw_state_t State;
    logic                  ForI;
    logic [VPN_W-1:0]  VA;
    logic [2:0]            Level;
    logic [PPN_W-1:0]  Base;
    logic [ASID_W-1:0] Asid;

    logic Valid;
    logic Readable;
    logic Writable;
    logic Executable;
    logic User;
    logic Global;
    logic Accessed;
    logic Dirty;
    logic [PPN_W-1:0] PhysPageNum;
    logic       Napot;
    logic [1:0] Pbmt;
    logic [6:0] Reserved;

    logic unused_bits;

    if (DATA_WIDTH == 64)
    begin:gen_pte64
        // Extracts the Napot, Pbmt and reserved PTE bits of an RV64 page-table entry.
        always_comb
        begin
            Napot       = PtwReadData[63];
            Pbmt        = PtwReadData[62:61];
            Reserved    = PtwReadData[60:54];
            unused_bits = ^{VAddrI[63:57], VAddrI[11:0], VAddrD[63:57], VAddrD[11:0], PtwReadData[9:8]};
        end
    end:gen_pte64
    else
    begin:gen_pte32
        // Ties the Napot, Pbmt and reserved PTE bits to zero for an RV32 page-table entry.
        always_comb
        begin
            Napot       = 1'b0;
            Pbmt        = 2'b00;
            Reserved    = 7'b0;
            unused_bits = ^{VAddrI[11:0], VAddrD[11:0], PtwReadData[9:8]};
        end
    end:gen_pte32

    logic [LEVELS-1:0][VPN_IDX_W-1:0] VPN;
    logic [LEVELS-1:0][VPN_IDX_W-1:0] ReqVPNI;
    logic [LEVELS-1:0][VPN_IDX_W-1:0] ReqVPND;

    // Splits the request virtual addresses into per-level VPN fields.
    always_comb
    begin
        VPN = VA;
        for (int l = 0; l < LEVELS; l++)
        begin
            ReqVPNI[l] = VAddrI[12 + l * VPN_IDX_W +: VPN_IDX_W];
            ReqVPND[l] = VAddrD[12 + l * VPN_IDX_W +: VPN_IDX_W];
        end
    end

    logic Evaluate;
    logic Invalid;
    logic Pointer;
    logic Misaligned;
    logic Descend;
    logic Leaf;
    logic WalkFault;
    logic [VPN_IDX_W-1:0] VpnSeg;
    logic [PPN_W-1:0] SuperMask;

    // Decodes the page-table entry, classifies it as invalid, pointer or leaf and drives the walk address and the TLB refill.
    always_comb
    begin
        Valid       = PtwReadData[0];
        Readable    = PtwReadData[1];
        Writable    = PtwReadData[2];
        Executable  = PtwReadData[3];
        User        = PtwReadData[4];
        Global      = PtwReadData[5];
        Accessed    = PtwReadData[6];
        Dirty       = PtwReadData[7];
        PhysPageNum = PtwReadData[PPN_W+9:10];

        VpnSeg     = '0;
        for (int l = 0; l < LEVELS; l++)
        begin
            if (l == int'(Level))
                VpnSeg = VPN[l];
        end
        SuperMask  = (PPN_W'(1) << (Level * VPN_IDX_W)) - PPN_W'(1);

        Evaluate   = (State == PTW_READ) && !PtwAddrFault && PtwReadDone;
        Invalid    = !Valid || (!Readable && Writable) || Napot || (Pbmt != 2'b00) || (Reserved != 7'b0);
        Pointer    = !Readable && !Executable;
        Misaligned = (PhysPageNum & SuperMask) != '0;
        Descend    = Evaluate && !Invalid && Pointer && (Level != 3'd0) && !(Dirty || Accessed || User);
        Leaf       = Evaluate && !Invalid && !Pointer && !Misaligned;
        WalkFault  = ((State == PTW_READ) && PtwAddrFault) || (Evaluate && !Descend && !Leaf);

        PtwAddr     = {Base, VpnSeg, PTE_OFF_W'(0)};
        PtwReadEn   = (State == PTW_READ) && !PtwAddrFault;
        RefillI     = Leaf && ForI;
        RefillD     = Leaf && !ForI;
        RefillVPN   = VA;
        RefillPPN   = PhysPageNum;
        RefillLevel = Level;
        RefillFlags = {Global, Dirty, Accessed, User, Executable, Writable, Readable};
        RefillAsid  = Asid;
        PTWBusy     = (State == PTW_READ) || ReqI || ReqD;
    end

    // Registers the walk state, the requester, the virtual address, level, base and the fault flags.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State     <= PTW_IDLE;
            ForI      <= 1'b0;
            VA        <= '0;
            Level     <= 3'd0;
            Base      <= '0;
            Asid      <= '0;
            FaultI    <= 1'b0;
            FaultAccI <= 1'b0;
            FaultD    <= 1'b0;
            FaultAccD <= 1'b0;
        end
        else
        begin
            if (State == PTW_IDLE)
            begin
                if (ReqD || ReqI)
                begin
                    State <= PTW_READ;
                    ForI  <= !ReqD;
                    if (ReqD)
                        VA <= ReqVPND;
                    else
                        VA <= ReqVPNI;
                    Level <= 3'(vm_levels(SatpMode) - 1);
                    Base  <= SatpPpn;
                    Asid  <= SatpAsid;
                end
            end
            else if (Descend)
            begin
                Base  <= PhysPageNum;
                Level <= Level - 3'd1;
            end
            else if (Leaf || WalkFault)
            begin
                State <= PTW_IDLE;
            end

            if (WalkFault && ForI)
            begin
                FaultI    <= 1'b1;
                FaultAccI <= PtwAddrFault;
            end
            else if (FaultClearI)
            begin
                FaultI    <= 1'b0;
                FaultAccI <= 1'b0;
            end

            if (WalkFault && !ForI)
            begin
                FaultD    <= 1'b1;
                FaultAccD <= PtwAddrFault;
            end
            else if (FaultClearD)
            begin
                FaultD    <= 1'b0;
                FaultAccD <= 1'b0;
            end
        end
    end

endmodule

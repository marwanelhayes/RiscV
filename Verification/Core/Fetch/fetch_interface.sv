import shared_pkg::*;
import fetch_item_pkg::*;

// Instantiated in fetch_wr as fetch_intf.
interface fetch_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic rst;
    priv_mode_t PrivMode;
    logic [7:0] PmpCfg [PMP_ENTRIES];
    logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
    logic [FINAL_DATA_WIDTH-1:0] PCF;
    logic                        StallD;
    logic                        FlushD;
    vm_mode_t                    SatpMode;
    logic [MMU_ASID_W-1:0]       SatpAsid;
    logic                        MStatusSUM, MStatusMXR, TLBFlush;
    logic                        TLBFlushAnyVA, TLBFlushAnyAsid;
    logic [MMU_VPN_W-1:0]        TLBFlushVPN;
    logic [MMU_ASID_W-1:0]       TLBFlushAsid;
    logic                        RefillI;
    logic [MMU_VPN_W-1:0]        RefillVPN;
    logic [MMU_PPN_W-1:0]        RefillPPN;
    logic [2:0]                  RefillLevel;
    logic [6:0]                  RefillFlags;
    logic [MMU_ASID_W-1:0]       RefillAsid;
    logic                        FaultI, FaultAccI;
    logic                        FenceIM;
    logic                        InvalidateAll, InvalidateDone;
    logic                        RespErr;
    logic [FINAL_ADDR_WIDTH-1:0] ErrLo, ErrHi;
    int                          CacheWays;
    logic                        WalkForce;
    logic                        FlushUnderStall;
    logic [MMU_PPN_W-1:0]        WalkPPN;
    logic [6:0]                  WalkFlags;

    logic [FINAL_DATA_WIDTH-1:0] PCPlus4D;
    logic [INSTR_WIDTH-1:0]      InstructionD;
    logic                        ValidD;
    logic                        FetchExcD;
    exc_cause_t                  FetchExcCauseD;
    logic [FINAL_DATA_WIDTH-1:0] PCPlus4F;
    logic                        CacheHitF;
    logic                        IsCompressedD, FetchExcHiD;
    logic [FINAL_DATA_WIDTH-1:0] FetchVAddrF;
    logic                        ITLBMissF, FaultClearI;
    logic [FINAL_DATA_WIDTH-1:0] PCF_delay;

    logic                        CacheHitRawF;
    logic [15:0]                 ParcelF;

    logic                        ITLBHit, ITLBVAFault;
    logic [2:0]                  HitLevel, HitClass;

    logic StallBit, FlushBit;
    logic TLBFlushBit;
    logic TLBFlushAnyVABit, TLBFlushAnyAsidBit;
    logic [MMU_VPN_W-1:0]  TLBFlushVPNBit;
    logic [MMU_ASID_W-1:0] TLBFlushAsidBit;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output PrivMode, PmpCfg, PmpAddr;
        output SatpMode, SatpAsid, MStatusSUM, MStatusMXR, TLBFlushBit;
        output TLBFlushAnyVABit, TLBFlushAnyAsidBit, TLBFlushVPNBit, TLBFlushAsidBit;
        output PCF;
        output StallBit;
        output FlushBit;
        input  PCPlus4D;
        input  InstructionD;
        input  ValidD;
        input  FetchExcD;
        input  FetchExcCauseD;
        input  PCPlus4F;
        input  CacheHitF;
        input  IsCompressedD;
        input  FetchExcHiD;
        input  FetchVAddrF;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1ns;
        input rst;
        input PrivMode, PmpCfg, PmpAddr;
        input SatpMode, SatpAsid, MStatusSUM, MStatusMXR, TLBFlush;
        input TLBFlushAnyVA, TLBFlushAnyAsid, TLBFlushVPN, TLBFlushAsid;
        input RefillI, RefillVPN, RefillPPN, RefillLevel, RefillFlags, RefillAsid, FaultI, FaultAccI;
        input FenceIM, CacheHitRawF, ParcelF;
        input ITLBHit, ITLBVAFault, HitLevel, HitClass;
        input ITLBMissF, FaultClearI;
        input PCF;
        input StallD;
        input FlushD;
        input PCPlus4D;
        input InstructionD;
        input ValidD;
        input FetchExcD;
        input FetchExcCauseD;
        input PCPlus4F;
        input CacheHitF;
        input IsCompressedD;
        input FetchExcHiD;
        input FetchVAddrF;
        input StallBit;
        input FlushBit;
    endclocking:pck

    // Drives idle values onto the interface signals at reset.
    task initialize;
        rst    <= 1'b0;
        PrivMode <= MachineMode;
        PmpCfg <= '{0:8'h1f, default:'0};
        PmpAddr <= '{0:'1, default:'0};
        SatpMode <= Bare;
        SatpAsid <= '0;
        MStatusSUM <= 1'b0;
        MStatusMXR <= 1'b0;
        TLBFlushBit <= 1'b0;
        TLBFlushAnyVABit <= 1'b0;
        TLBFlushAnyAsidBit <= 1'b0;
        TLBFlushVPNBit <= '0;
        TLBFlushAsidBit <= '0;
        PCF    <= '0;
        StallBit <= 1'b0;
        FlushBit <= 1'b0;
        PCF_delay <= '0;
        InvalidateAll <= 1'b0;
        FenceIM <= 1'b0;
        RespErr <= 1'b0;
        ErrLo <= '0;
        ErrHi <= '1;
        WalkForce <= 1'b0;
        FlushUnderStall <= 1'b0;
        WalkPPN <= '0;
        WalkFlags <= '0;
        repeat(5) @(posedge clk);
        rst    <= 1'b1;
    endtask:initialize

    // Drives the driver item onto the interface through the master clocking block.
    task drv2intf (fetch_item drv);
        @(mck);
        mck.rst <= drv.rst;
        mck.StallBit <= drv.StallD;
        mck.FlushBit <= drv.FlushD;
        if(pck.StallD)
        begin
            mck.PCF <= PCF;
            mck.TLBFlushBit <= 1'b0;
        end
        else
        begin
            if (drv.Seq && pck.rst && !pck.FlushD)
            begin
                mck.PCF <= pck.PCPlus4F;
            end
            else
            begin
                mck.PCF <= drv.PCF;
            end
            mck.PrivMode <= drv.PrivMode;
            mck.PmpCfg <= drv.PmpCfg;
            mck.PmpAddr <= drv.PmpAddr;
            mck.SatpMode <= drv.SatpMode;
            mck.SatpAsid <= drv.SatpAsid;
            mck.MStatusSUM <= drv.MStatusSUM;
            mck.MStatusMXR <= drv.MStatusMXR;
            mck.TLBFlushBit <= drv.TLBFlush;
            mck.TLBFlushAnyVABit <= drv.TLBFlushAnyVA;
            mck.TLBFlushAnyAsidBit <= drv.TLBFlushAnyAsid;
            mck.TLBFlushVPNBit <= drv.TLBFlushVPN;
            mck.TLBFlushAsidBit <= drv.TLBFlushAsid;
        end
    endtask:drv2intf

    // Copies the interface signals into the monitor item through the passive clocking block.
    task intf2mon (fetch_item mon);
        @(pck);
        mon.rst          = pck.rst;
        mon.PrivMode = pck.PrivMode;
        mon.PmpCfg = pck.PmpCfg;
        mon.PmpAddr = pck.PmpAddr;
        mon.SatpMode     = pck.SatpMode;
        mon.SatpAsid     = pck.SatpAsid;
        mon.MStatusSUM   = pck.MStatusSUM;
        mon.MStatusMXR   = pck.MStatusMXR;
        mon.TLBFlush     = pck.TLBFlush;
        mon.TLBFlushAnyVA   = pck.TLBFlushAnyVA;
        mon.TLBFlushAnyAsid = pck.TLBFlushAnyAsid;
        mon.TLBFlushVPN  = pck.TLBFlushVPN;
        mon.TLBFlushAsid = pck.TLBFlushAsid;
        mon.RefillI      = pck.RefillI;
        mon.RefillVPN    = pck.RefillVPN;
        mon.RefillPPN    = pck.RefillPPN;
        mon.RefillLevel  = pck.RefillLevel;
        mon.RefillAsid   = pck.RefillAsid;
        mon.ITLBHit      = pck.ITLBHit;
        mon.ITLBVAFault  = pck.ITLBVAFault;
        mon.HitLevel     = pck.HitLevel;
        mon.HitClass     = pck.HitClass;
        mon.RefillFlags  = pck.RefillFlags;
        mon.FaultI       = pck.FaultI;
        mon.FaultAccI    = pck.FaultAccI;
        mon.FenceIM      = pck.FenceIM;
        mon.CacheHitRawF = pck.CacheHitRawF;
        mon.ParcelF      = pck.ParcelF;
        mon.ITLBMissF    = pck.ITLBMissF;
        mon.FaultClearI  = pck.FaultClearI;
        mon.PCF          = pck.PCF;
        mon.StallD       = pck.StallD;
        mon.FlushD       = pck.FlushD;
        mon.StallBit     = pck.StallBit;
        mon.FlushBit     = pck.FlushBit;
        mon.PCPlus4D     = pck.PCPlus4D;
        mon.InstructionD = pck.InstructionD;
        mon.ValidD       = pck.ValidD;
        mon.FetchExcD    = pck.FetchExcD;
        mon.FetchExcCauseD = pck.FetchExcCauseD;
        mon.PCPlus4F     = pck.PCPlus4F;
        mon.CacheHitF    = pck.CacheHitF;
        mon.IsCompressedD = pck.IsCompressedD;
        mon.FetchExcHiD  = pck.FetchExcHiD;
        mon.FetchVAddrF  = pck.FetchVAddrF;
    endtask:intf2mon

endinterface: fetch_interface

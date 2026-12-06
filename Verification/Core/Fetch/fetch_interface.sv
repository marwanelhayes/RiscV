// =============================================================================
// fetch_interface.sv
// -----------------------------------------------------------------------------
// Fetch stage verification interface for RISC-V processor.
//
// UVM Cookbook compliant structure:
//   - Two clocking blocks (mck = master, pck = passive monitor)
//   - Master outputs use #CLK skew, all inputs use #1step
//   - No modports (per project requirement)
//   - Bus Functional Model (BFM) tasks live in the interface and are invoked
//     from the driver
//   - drv2intf holds PCF on cache miss to mirror writeback-stage stall; the PC
//     is PCPlus4F in straight-line code and the item's target right after a
//     redirect (FlushD) or when the item asks for a jump
//   - The driver issues stall/flush *requests* (StallBit/FlushBit); fetch_top
//     turns them into the DUT pins: StallD = StallBit | miss, and
//     FlushD = FlushBit & !StallD (a redirect never meets a stall, as in the
//     pipeline contract). The monitor samples both requests and pins.
//   - The walker answer (Refill*, FaultI, FaultAccI) is driven by the walker
//     stand-in in fetch_top; an ITLB miss also stalls IF/ID there.
// =============================================================================
import shared_pkg::*;
import fetch_item_pkg::*;

interface fetch_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT input signals ────────────────────────────────────────────────────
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
    logic [6:0]                  RefillFlags;     // {G, D, A, U, X, W, R}
    logic [MMU_ASID_W-1:0]       RefillAsid;
    logic                        FaultI, FaultAccI;
    logic                        FenceIM;

    // ─── DUT output signals ──────────────────────────────────────────────────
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
    logic [FINAL_DATA_WIDTH-1:0] PCF_delay; // also an output for monitoring

    // Views of the cache and the parcel read (tied from the DUT, never driven)
    logic                        CacheHitRawF;
    logic [15:0]                 ParcelF;

    // Coverage view of the ITLB (fetch_top ties it from the DUT; zero in the core)
    logic                        ITLBHit, ITLBVAFault;
    logic [2:0]                  HitLevel, HitClass;

    logic StallBit, FlushBit;          // stall / flush requests (driven by the driver)
    logic TLBFlushBit;                 // TLB flush request; fetch_top drops it on a cache miss
    logic TLBFlushAnyVABit, TLBFlushAnyAsidBit;
    logic [MMU_VPN_W-1:0]  TLBFlushVPNBit;
    logic [MMU_ASID_W-1:0] TLBFlushAsidBit;

    // ─── Master clocking block (driver view) ─────────────────────────────────
    // Outputs (DUT inputs) use #CLK; inputs (DUT outputs) use #1step.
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

    // ─── Passive clocking block (monitor view) ───────────────────────────────
    // All signals are inputs, sampled with #1step.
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

    // ─── Initialization task (BFM) ───────────────────────────────────────────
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
        repeat(5) @(posedge clk);
        rst    <= 1'b1;
    endtask:initialize

    // ─── Driver to interface task (BFM) ──────────────────────────────────────
    // Applies the stimulus and honours the cache-miss handshake:
    //   - On a hit, the requested PCF, StallD, and FlushD are issued.
    //   - On a miss, PCF is held (mirrors the writeback-stage stall that
    //     prevents the PC from advancing during a refill) and StallD is
    //     forced high so the IF/ID pipeline register does not advance.
    task drv2intf (fetch_item drv);
        @(mck);
        mck.rst <= drv.rst;
        //mck.PCF <= PCF_delay; // for monitoring the requested PCF regardless of cache hit/miss
        mck.StallBit <= drv.StallD;
        mck.FlushBit <= drv.FlushD;
        if(pck.StallD) // Stall on cache miss or if the sequence item explicitly requests a stall
        begin
            mck.PCF <= PCF;     // hold current PCF
            mck.TLBFlushBit <= 1'b0;   // a flush commits only while the pipeline advances
        end
        else
        begin
            if (drv.Seq && pck.rst && !pck.FlushD)
            begin
                mck.PCF <= pck.PCPlus4F;    // straight-line code: the PC register takes the next sequential PC
            end
            else
            begin
                mck.PCF <= drv.PCF;         // redirect target (or a jump without a flush)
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

    // ─── Interface to monitor task (BFM) ─────────────────────────────────────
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

// =============================================================================
// tlb_interface.sv
// -----------------------------------------------------------------------------
// TLB interface: DUT signals, clocking blocks, and the tasks used by the base
// driver/monitor (initialize, drv2intf, intf2mon). HitIdx is the lowest hitting
// entry, tied from the DUT by tlb_top for coverage only.
// =============================================================================
import shared_pkg::*;
import tlb_item_pkg::*;
interface tlb_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic rst;
    logic [31:0] VAddr;
    logic IsFetch;
    logic IsStore;
    priv_mode_t Mode;
    logic Sum;
    logic Mxr;
    logic RefillEn;
    logic [19:0] RefillVPN;
    logic [21:0] RefillPPN;
    logic RefillMega;
    logic [5:0] RefillFlags;
    logic FlushAll;
    logic TLBHit;
    logic [33:0] PAddr;
    logic PageFault;
    int HitIdx;
    logic [5:0] HitFlags;
    logic HitMega;

    // For the clocking block, directions are from the testbench's point of view
    clocking mck @(posedge clk);
        default input #1step output #CLK;

        output rst;
        output VAddr;
        output IsFetch;
        output IsStore;
        output Mode;
        output Sum;
        output Mxr;
        output RefillEn;
        output RefillVPN;
        output RefillPPN;
        output RefillMega;
        output RefillFlags;
        output FlushAll;

        input  TLBHit;
        input  PAddr;
        input  PageFault;
        input  HitIdx;
        input  HitFlags;
        input  HitMega;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;

        input  rst;
        input  VAddr;
        input  IsFetch;
        input  IsStore;
        input  Mode;
        input  Sum;
        input  Mxr;
        input  RefillEn;
        input  RefillVPN;
        input  RefillPPN;
        input  RefillMega;
        input  RefillFlags;
        input  FlushAll;
        input  TLBHit;
        input  PAddr;
        input  PageFault;
        input  HitIdx;
        input  HitFlags;
        input  HitMega;
    endclocking:pck

    // Reset for five cycles, then release
    task initialize;
        rst = 0;
        VAddr = 0;
        IsFetch = 0;
        IsStore = 0;
        Mode = SupervisorMode;
        Sum = 0;
        Mxr = 0;
        RefillEn = 0;
        RefillVPN = 0;
        RefillPPN = 0;
        RefillMega = 0;
        RefillFlags = 0;
        FlushAll = 0;
        repeat(5)
        begin
            @(mck);
        end
        rst = 1;
    endtask:initialize

    task drv2intf (tlb_item drv);
        @(mck);
        mck.rst <= drv.rst;
        mck.VAddr <= drv.VAddr;
        mck.IsFetch <= drv.IsFetch;
        mck.IsStore <= drv.IsStore;
        mck.Mode <= drv.Mode;
        mck.Sum <= drv.Sum;
        mck.Mxr <= drv.Mxr;
        mck.RefillEn <= drv.RefillEn;
        mck.RefillVPN <= drv.RefillVPN;
        mck.RefillPPN <= drv.RefillPPN;
        mck.RefillMega <= drv.RefillMega;
        mck.RefillFlags <= drv.RefillFlags;
        mck.FlushAll <= drv.FlushAll;
    endtask:drv2intf

    task intf2mon (tlb_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.VAddr = pck.VAddr;
        mon.IsFetch = pck.IsFetch;
        mon.IsStore = pck.IsStore;
        mon.Mode = pck.Mode;
        mon.Sum = pck.Sum;
        mon.Mxr = pck.Mxr;
        mon.RefillEn = pck.RefillEn;
        mon.RefillVPN = pck.RefillVPN;
        mon.RefillPPN = pck.RefillPPN;
        mon.RefillMega = pck.RefillMega;
        mon.RefillFlags = pck.RefillFlags;
        mon.FlushAll = pck.FlushAll;
        mon.TLBHit = pck.TLBHit;
        mon.PAddr = pck.PAddr;
        mon.PageFault = pck.PageFault;
        mon.HitIdx = pck.HitIdx;
        mon.HitFlags = pck.HitFlags;
        mon.HitMega = pck.HitMega;
    endtask:intf2mon

    modport RISC (clocking pck);
endinterface: tlb_interface

// =============================================================================
// clint_interface.sv
// -----------------------------------------------------------------------------
// CLINT verification interface: APB4 master side (driver, clocking block mck)
// and a per-clock sample of every port (monitor, clocking block pck).
//
// drv2intf runs one APB transfer (AMBA APB IHI 0024): a setup cycle (PSel = 1,
// PEnable = 0), an access cycle (PEnable = 1, no wait states), then Gap idle
// cycles; it returns right after the clock edge that ends the access (or the
// last idle cycle), so the next transfer can start in the very next cycle.
// PRData and PSlvErr of the access cycle go back into the item, which the RAL
// adapter reads after item_done.
// =============================================================================
import shared_pkg::*;
import clint_item_pkg::*;

interface clint_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT input signals ──────────────────────────────────────────────────
    logic               rst;
    logic               PSel;
    logic               PEnable;
    logic               PWrite;
    logic [15:0]        PAddr;
    logic [31:0]        PWData;
    logic [3:0]         PStrb;

    // ─── DUT output signals ─────────────────────────────────────────────────
    logic [31:0]        PRData;
    logic               PReady;
    logic               PSlvErr;
    logic               MTimerIrq;
    logic               MSoftIrq;
    logic [63:0]        MTime;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb;
        input  PRData, PSlvErr;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb;
        input PRData, PReady, PSlvErr, MTimerIrq, MSoftIrq, MTime;
    endclocking:pck

    // Reset low for a few cycles, then released; ends on a clock edge
    task initialize ();
        rst <= 1'b0;
        PSel <= 1'b0;
        PEnable <= 1'b0;
        PWrite <= 1'b0;
        PAddr <= '0;
        PWData <= '0;
        PStrb <= '0;
        repeat(5) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    // One APB transfer. Entered and left on a clock edge (see the header).
    task drv2intf (clint_item drv);
        mck.rst <= drv.rst;
        mck.PSel <= 1'b1;
        mck.PEnable <= 1'b0;
        mck.PWrite <= drv.PWrite;
        mck.PAddr <= drv.PAddr;
        mck.PWData <= drv.PWData;
        mck.PStrb <= drv.PStrb;
        @(mck);
        mck.PEnable <= 1'b1;
        @(mck);
        drv.PRData = mck.PRData;
        drv.PSlvErr = mck.PSlvErr;
        repeat(drv.Gap)
        begin
            mck.PSel <= 1'b0;
            mck.PEnable <= 1'b0;
            @(mck);
        end
    endtask:drv2intf

    // Bus idle for a few cycles (after the last transfer of a phase of the test)
    task idle ();
        mck.PSel <= 1'b0;
        mck.PEnable <= 1'b0;
        repeat(3) @(mck);
    endtask:idle

    task intf2mon (clint_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.PSel = pck.PSel;
        mon.PEnable = pck.PEnable;
        mon.PWrite = pck.PWrite;
        mon.PAddr = pck.PAddr;
        mon.PWData = pck.PWData;
        mon.PStrb = pck.PStrb;
        mon.PRData = pck.PRData;
        mon.PReady = pck.PReady;
        mon.PSlvErr = pck.PSlvErr;
        mon.MTimerIrq = pck.MTimerIrq;
        mon.MSoftIrq = pck.MSoftIrq;
        mon.MTime = pck.MTime;
    endtask:intf2mon

endinterface:clint_interface

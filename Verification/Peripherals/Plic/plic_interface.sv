// =============================================================================
// plic_interface.sv
// -----------------------------------------------------------------------------
// PLIC bench interface: APB4 slave signals, the source lines and the two
// interrupt outputs. mck = driver (APB master), pck = monitor (one sample per
// clock, taken just before the edge, like the flops).
//
// drv2intf runs one AMBA APB transfer: setup phase (PSel, PEnable low), access
// phase (PEnable high), then the bus returns to idle. The access-phase read
// data and PSlvErr are copied back into the item so a RAL adapter and the
// sequences can read them.
// =============================================================================
import shared_pkg::*;
import plic_item_pkg::*;

interface plic_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT inputs ───────────────────────────────────────────────────────────
    logic                       rst;
    logic                       PSel;
    logic                       PEnable;
    logic                       PWrite;
    logic [PLIC_OFF_W-1:0]      PAddr;
    logic [31:0]                PWData;
    logic [3:0]                 PStrb;
    logic [PLIC_SOURCES:1]      IrqSources;

    // ─── DUT outputs ──────────────────────────────────────────────────────────
    logic [31:0]                PRData;
    logic                       PReady;
    logic                       PSlvErr;
    logic                       MExtIrq;
    logic                       SExtIrq;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, IrqSources;
        input  PRData, PReady, PSlvErr, MExtIrq, SExtIrq;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, IrqSources;
        input PRData, PReady, PSlvErr, MExtIrq, SExtIrq;
    endclocking:pck

    task initialize ();
        rst <= 1'b0;
        PSel <= 1'b0;
        PEnable <= 1'b0;
        PWrite <= 1'b0;
        PAddr <= '0;
        PWData <= '0;
        PStrb <= '0;
        IrqSources <= '0;
        repeat (3) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    task drv2intf (plic_item drv);
        if (!drv.rst)
        begin
            // Reset item: one cycle with rst low and the bus idle
            @(mck);
            mck.rst <= 1'b0;
            mck.PSel <= 1'b0;
            mck.PEnable <= 1'b0;
            mck.IrqSources <= drv.IrqSources;
            @(mck);
            mck.rst <= 1'b1;
        end
        else if (drv.Kind == K_LEVEL)
        begin
            @(mck);
            mck.IrqSources <= drv.IrqSources;
        end
        else
        begin
            @(mck);                                 // setup phase
            mck.rst <= 1'b1;
            mck.PSel <= 1'b1;
            mck.PEnable <= 1'b0;
            mck.PWrite <= drv.PWrite;
            mck.PAddr <= drv.PAddr;
            mck.PWData <= drv.PWData;
            mck.PStrb <= drv.PStrb;
            mck.IrqSources <= drv.IrqSources;
            @(mck);                                 // access phase
            mck.PEnable <= 1'b1;
            @(mck);                                 // end of access: PReady is always 1, capture the response
            drv.PRData = mck.PRData;
            drv.PSlvErr = mck.PSlvErr;
            mck.PSel <= 1'b0;
            mck.PEnable <= 1'b0;
        end
    endtask:drv2intf

    task intf2mon (plic_item mon);
        @(pck);
        mon.rst = (pck.rst === 1'b1);
        mon.PSel = (pck.PSel === 1'b1);
        mon.PEnable = (pck.PEnable === 1'b1);
        mon.PWrite = (pck.PWrite === 1'b1);
        mon.PAddr = pck.PAddr;
        mon.PWData = pck.PWData;
        mon.PStrb = pck.PStrb;
        mon.IrqSources = pck.IrqSources;
        mon.PRData = pck.PRData;
        mon.PReady = pck.PReady;
        mon.PSlvErr = pck.PSlvErr;
        mon.MExtIrq = pck.MExtIrq;
        mon.SExtIrq = pck.SExtIrq;
    endtask:intf2mon

endinterface:plic_interface

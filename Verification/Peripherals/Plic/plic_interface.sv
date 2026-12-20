import shared_pkg::*;
import plic_item_pkg::*;

// Instantiated in plic_top as intf.
interface plic_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    logic                       rst;
    logic                       PSel;
    logic                       PEnable;
    logic                       PWrite;
    logic [PLIC_OFF_W-1:0]      PAddr;
    logic [31:0]                PWData;
    logic [3:0]                 PStrb;
    logic [PLIC_SOURCES:1]      IrqSources;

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

    // Drives all APB master inputs and the reset to their idle values.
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

    // Drives one APB transfer from a PLIC item on the master clock.
    task drv2intf (plic_item drv);
        if (!drv.rst)
        begin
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
            @(mck);
            mck.rst <= 1'b1;
            mck.PSel <= 1'b1;
            mck.PEnable <= 1'b0;
            mck.PWrite <= drv.PWrite;
            mck.PAddr <= drv.PAddr;
            mck.PWData <= drv.PWData;
            mck.PStrb <= drv.PStrb;
            mck.IrqSources <= drv.IrqSources;
            @(mck);
            mck.PEnable <= 1'b1;
            @(mck);
            drv.PRData = mck.PRData;
            drv.PSlvErr = mck.PSlvErr;
            mck.PSel <= 1'b0;
            mck.PEnable <= 1'b0;
        end
    endtask:drv2intf

    // Samples one APB cycle into a PLIC item on the monitor clock.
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

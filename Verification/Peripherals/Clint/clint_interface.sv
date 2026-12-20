import shared_pkg::*;
import clint_item_pkg::*;

// Instantiated in clint_top as intf.
interface clint_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic               rst;
    bit                 rtc_i = 1;
    int unsigned        ratio = 4;
    logic               PSplit;
    logic               PSel;
    logic               PEnable;
    logic               PWrite;
    logic [15:0]        PAddr;
    logic [31:0]        PWData;
    logic [3:0]         PStrb;

    logic [31:0]        PRData;
    logic               PReady;
    logic               PSlvErr;
    logic               MTimerIrq;
    logic               MSoftIrq;
    logic [63:0]        MTime;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, PSplit, PSel, PEnable, PWrite, PAddr, PWData, PStrb;
        input  PRData, PSlvErr;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, rtc_i, PSplit, PSel, PEnable, PWrite, PAddr, PWData, PStrb;
        input PRData, PReady, PSlvErr, MTimerIrq, MSoftIrq, MTime;
    endclocking:pck

    // Drives reset low for a few cycles and then releases it on a clock edge.
    task initialize ();
        rst <= 1'b0;
        PSplit <= 1'b0;
        PSel <= 1'b0;
        PEnable <= 1'b0;
        PWrite <= 1'b0;
        PAddr <= '0;
        PWData <= '0;
        PStrb <= '0;
        repeat(5) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    // Drives one APB transfer and then the idle gap of the item.
    task drv2intf (clint_item drv);
        mck.rst <= drv.rst;
        mck.PSplit <= drv.PSplit;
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

    // Holds the bus idle for a few cycles.
    task idle ();
        mck.PSel <= 1'b0;
        mck.PEnable <= 1'b0;
        repeat(3) @(mck);
    endtask:idle

    // Samples the interface signals of one clock cycle into the monitor item.
    task intf2mon (clint_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.rtc_i = pck.rtc_i;
        mon.PSplit = pck.PSplit;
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

import shared_pkg::*;
import clint_item_pkg::*;

// Instantiated in clint as Tap, bound by clint_top.
interface clint_interface
(
    input logic                  clk,
    input logic                  rst,
    input logic                  rtc_i,
    input logic                  PSel,
    input logic                  PEnable,
    input logic                  PWrite,
    input logic                  PSplit,
    input logic [15:0]           PAddr,
    input logic [31:0]           PWData,
    input logic [3:0]            PStrb,
    input logic [31:0]           PRData,
    input logic                  PReady,
    input logic                  PSlvErr,
    input logic                  MTimerIrq,
    input logic                  MSoftIrq,
    input logic [63:0]           MTime
);

    clocking pck @(posedge clk);
        default input #1step;
        input rst, rtc_i, PSel, PEnable, PWrite, PSplit, PAddr, PWData;
        input PStrb, PRData, PReady, PSlvErr, MTimerIrq, MSoftIrq, MTime;
    endclocking:pck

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

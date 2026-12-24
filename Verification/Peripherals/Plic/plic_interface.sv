import shared_pkg::*;
import plic_item_pkg::*;

// Instantiated in plic as Tap, bound by plic_top.
interface plic_interface
(
    input logic                  clk,
    input logic                  rst,
    input logic                  PSel,
    input logic                  PEnable,
    input logic                  PWrite,
    input logic [PLIC_OFF_W-1:0] PAddr,
    input logic [31:0]           PWData,
    input logic [3:0]            PStrb,
    input logic [PLIC_SOURCES:1] IrqSources,
    input logic [31:0]           PRData,
    input logic                  PReady,
    input logic                  PSlvErr,
    input logic                  MExtIrq,
    input logic                  SExtIrq
);

    clocking pck @(posedge clk);
        default input #1step;
        input rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, IrqSources;
        input PRData, PReady, PSlvErr, MExtIrq, SExtIrq;
    endclocking:pck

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

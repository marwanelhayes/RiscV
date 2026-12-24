import shared_pkg::*;
import uart_item_pkg::*;

// Instantiated in uart_16550 as Tap, bound by uart_top.
interface uart_interface
(
    input logic                  clk,
    input logic                  rst,
    input logic                  PSel,
    input logic                  PEnable,
    input logic                  PWrite,
    input logic [7:0]            PAddr,
    input logic [31:0]           PWData,
    input logic [3:0]            PStrb,
    input logic [7:0]            RxByte,
    input logic                  RxValid,
    input logic [31:0]           PRData,
    input logic                  PReady,
    input logic                  PSlvErr,
    input logic [7:0]            TxByte,
    input logic                  TxValid,
    input logic                  Irq,
    input logic [CNT_W-1:0]      RxCount,
    input logic                  Dlab,
    input logic                  ThrePending,
    input logic [3:0]            Ier,
    input logic                  FifoEn,
    input logic [5:0]            Mcr,
    input logic [3:0]            MsrDelta
);

    clocking pck @(posedge clk);
        default input #1step;
        input rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, RxByte;
        input RxValid, PRData, PReady, PSlvErr, TxByte, TxValid, Irq, RxCount;
        input Dlab, ThrePending, Ier, FifoEn, Mcr, MsrDelta;
    endclocking:pck

    // Samples one APB cycle into a UART item on the monitor clock.
    task intf2mon (uart_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.PSel = pck.PSel;
        mon.PEnable = pck.PEnable;
        mon.PWrite = pck.PWrite;
        mon.PAddr = pck.PAddr;
        mon.PWData = pck.PWData;
        mon.PStrb = pck.PStrb;
        mon.RxByte = pck.RxByte;
        mon.RxValid = pck.RxValid;
        mon.PRData = pck.PRData;
        mon.PReady = pck.PReady;
        mon.PSlvErr = pck.PSlvErr;
        mon.TxByte = pck.TxByte;
        mon.TxValid = pck.TxValid;
        mon.Irq = pck.Irq;
        mon.RxCount = pck.RxCount;
        mon.Dlab = pck.Dlab;
        mon.ThrePending = pck.ThrePending;
        mon.Ier = pck.Ier;
        mon.FifoEn = pck.FifoEn;
        mon.Mcr = pck.Mcr;
        mon.MsrDelta = pck.MsrDelta;
    endtask:intf2mon

endinterface:uart_interface

// =============================================================================
// uart_sva.sv
// -----------------------------------------------------------------------------
// UART assertions, bound by module type (uart_top):
//   bind uart_16550 uart_sva #(.OFF_W(OFF_W), .RX_DEPTH(RX_DEPTH)) UartSva (.*);
// Contract: card B7 (W3c) and UART_16550.md. Bus rules are read from the pins; the
// FIFO count and the interrupt state are the DUT's registers.
//   a_dr            LSR.DR == (FIFO count != 0), constant LSR bits
//   a_tx_once       TxValid exactly one cycle after each THR write, never otherwise
//   a_iir_id        IIR value (ID, FIFO-enable bits) from IER, FIFO count, ThrePending
//   a_iir_prio      RX data beats THR empty when both are pending
//   a_thre_clear    an IIR read that reports THRE clears ThrePending
//   a_irq           Irq = (ERBFI & DR) | (ETBEI & ThrePending), every cycle
//   a_fifo_count    count moves by push (not when full) minus pop (RBR read, DLAB 0)
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module uart_sva #(
    parameter int OFF_W    = 8,
    parameter int RX_DEPTH = UART_RX_DEPTH,
    localparam int CNT_W   = $clog2(RX_DEPTH) + 1
) (
    input logic                clk, rst,
    input logic                PSel, PEnable, PWrite,
    input logic [OFF_W-1:0]    PAddr,
    input logic [3:0]          PStrb,
    input logic [31:0]         PRData,
    input logic                TxValid, RxValid, Irq,
    input logic                Dlab, IerErbfi, IerEtbei, ThrePending, FifoEn,
    input logic [CNT_W-1:0]    RxCount
);
    logic InAccess, ReadIir, ReadLsr, ReadRbr, ThrWrite, RxIntr, ThreIntr, RxPush, RbrPop;
    logic [3:0] IirId;

    assign InAccess = PSel && PEnable && (PAddr[OFF_W-1:3] == '0);
    assign ReadIir  = InAccess && !PWrite && (PAddr[2:0] == 3'd2);
    assign ReadLsr  = InAccess && !PWrite && (PAddr[2:0] == 3'd5);
    assign ReadRbr  = InAccess && !PWrite && (PAddr[2:0] == 3'd0);
    assign ThrWrite = InAccess && PWrite && (PAddr[2] == 1'b0) && PStrb[0] && !Dlab;
    assign RxIntr   = IerErbfi && (RxCount != '0);
    assign ThreIntr = IerEtbei && ThrePending;
    assign IirId    = RxIntr ? 4'h4 : (ThreIntr ? 4'h2 : 4'h1);
    assign RxPush   = RxValid && (RxCount != CNT_W'(RX_DEPTH));
    assign RbrPop   = ReadRbr && !Dlab && (RxCount != '0);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    // LSR (register 5, lane 1 of word 1) = {0, TEMT, THRE, 0000, DR}
    a_dr: assert property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 4'b0000, (RxCount != '0)})
        else uvm_report_error("SVA_UART", "LSR is not {0,TEMT,THRE,0000,DR} with DR = FIFO not empty");
    a_dr_cover: cover property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 4'b0000, (RxCount != '0)});

    a_tx_once: assert property (1'b1 |=> TxValid == $past(ThrWrite))
        else uvm_report_error("SVA_UART", "TxValid is not one pulse per THR write");
    a_tx_once_cover: cover property (ThrWrite |=> TxValid ##1 !TxValid);

    // IIR (register 2, lane 2 of word 0): ID in [3:0], FIFO-enable in [7:6]
    a_iir_id: assert property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId})
        else uvm_report_error("SVA_UART", "IIR value wrong for the IER / FIFO / ThrePending state");
    a_iir_id_cover: cover property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId});

    a_iir_prio: assert property (ReadIir && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4)
        else uvm_report_error("SVA_UART", "IIR reports THRE while RX data is pending");
    a_iir_prio_cover: cover property (ReadIir && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4);

    a_thre_clear: assert property (ReadIir && !RxIntr && ThreIntr |=> !ThrePending)
        else uvm_report_error("SVA_UART", "IIR read reporting THRE did not clear ThrePending");
    a_thre_clear_cover: cover property (ReadIir && !RxIntr && ThreIntr |=> !ThrePending);

    a_irq: assert property (Irq == (RxIntr || ThreIntr))
        else uvm_report_error("SVA_UART", "Irq differs from (ERBFI & DR) | (ETBEI & ThrePending)");
    a_irq_cover: cover property (Irq == (RxIntr || ThreIntr));

    a_fifo_count: assert property (1'b1 |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)))
        else uvm_report_error("SVA_UART", "RX FIFO count is not old + push - pop");
    a_fifo_count_cover: cover property (1'b1 |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)));

    c_rx_dropped: cover property (RxValid && RxCount == CNT_W'(RX_DEPTH) && !RbrPop);
    c_push_and_pop: cover property (RxPush && RbrPop);
    c_thre_rx_both: cover property (ReadIir && RxIntr && ThreIntr);
    c_irq_high: cover property (Irq);
endmodule

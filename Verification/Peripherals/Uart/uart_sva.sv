import uvm_pkg::*;
import shared_pkg::*;

// Used by uart_top via bind uart_16550.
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
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that a read of the LSR returns the fixed TEMT and THRE bits and the DR bit.
    a_dr: assert property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 4'b0000, (RxCount != '0)})
        else uvm_report_error("SVA_UART", "LSR is not {0,TEMT,THRE,0000,DR} with DR = FIFO not empty");
    // Covers an LSR read with the DR bit set or cleared.
    a_dr_cover: cover property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 4'b0000, (RxCount != '0)});

    // Checks that TxValid pulses once for each THR write.
    a_tx_once: assert property (1'b1 |=> TxValid == $past(ThrWrite))
        else uvm_report_error("SVA_UART", "TxValid is not one pulse per THR write");
    // Covers a THR write followed by a single TX valid pulse.
    a_tx_once_cover: cover property (ThrWrite |=> TxValid ##1 !TxValid);

    // Checks that a read of the IIR returns the identification and FIFO-enable bits.
    a_iir_id: assert property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId})
        else uvm_report_error("SVA_UART", "IIR value wrong for the IER / FIFO / ThrePending state");
    // Covers an IIR read with the identification and FIFO-enable bits.
    a_iir_id_cover: cover property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId});

    // Checks that the IIR reports RX data ahead of THRE when both are pending.
    a_iir_prio: assert property (ReadIir && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4)
        else uvm_report_error("SVA_UART", "IIR reports THRE while RX data is pending");
    // Covers an IIR read with both RX data and THRE pending.
    a_iir_prio_cover: cover property (ReadIir && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4);

    // Checks that reading the IIR with THRE as the source clears the THRE pending bit.
    a_thre_clear: assert property (ReadIir && !RxIntr && ThreIntr |=> !ThrePending)
        else uvm_report_error("SVA_UART", "IIR read reporting THRE did not clear ThrePending");
    // Covers an IIR read that clears the THRE pending bit.
    a_thre_clear_cover: cover property (ReadIir && !RxIntr && ThreIntr |=> !ThrePending);

    // Checks that Irq equals the RX data interrupt or the THRE interrupt.
    a_irq: assert property (Irq == (RxIntr || ThreIntr))
        else uvm_report_error("SVA_UART", "Irq differs from (ERBFI & DR) | (ETBEI & ThrePending)");
    // Covers a cycle with Irq asserted or deasserted.
    a_irq_cover: cover property (Irq == (RxIntr || ThreIntr));

    // Checks that the RX FIFO count changes by the push and pop of the cycle.
    a_fifo_count: assert property (1'b1 |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)))
        else uvm_report_error("SVA_UART", "RX FIFO count is not old + push - pop");
    // Covers an RX FIFO count update.
    a_fifo_count_cover: cover property (1'b1 |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)));

    // Covers a received byte arriving with the RX FIFO full.
    c_rx_dropped: cover property (RxValid && RxCount == CNT_W'(RX_DEPTH) && !RbrPop);
    // Covers an RX push and an RBR pop in the same cycle.
    c_push_and_pop: cover property (RxPush && RbrPop);
    // Covers an IIR read with RX data and THRE both pending.
    c_thre_rx_both: cover property (ReadIir && RxIntr && ThreIntr);
    // Covers a cycle with Irq high.
    c_irq_high: cover property (Irq);
endmodule

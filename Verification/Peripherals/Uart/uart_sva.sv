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
    input logic [31:0]         PWData,
    input logic                Dlab, IerErbfi, IerEtbei, ThrePending, FifoEn, IerElsi, IerEdssi, Oe,
    input logic [5:0]          Mcr,
    input logic [3:0]          MsrDelta,
    input logic [CNT_W-1:0]    RxCount
);
    logic InAccess, ReadIir, ReadLsr, ReadRbr, ThrWrite, RxIntr, ThreIntr, RlsIntr, RxPush, RxOverrun, RbrPop;
    logic [3:0] IirId, Lines, LinesPrev, Change;
    logic Loop, FcrWrite, RxClear, InValid, RxFull, ReadMsr, MsIntr;

    assign InAccess = PSel && PEnable && (PAddr[OFF_W-1:3] == '0);
    assign ReadIir  = InAccess && !PWrite && (PAddr[2:0] == 3'd2);
    assign ReadLsr  = InAccess && !PWrite && (PAddr[2:0] == 3'd5);
    assign ReadRbr  = InAccess && !PWrite && (PAddr[2:0] == 3'd0);
    assign ThrWrite = InAccess && PWrite && (PAddr[2] == 1'b0) && PStrb[0] && !Dlab;
    assign RxIntr   = IerErbfi && (RxCount != '0);
    assign ThreIntr = IerEtbei && ThrePending;
    assign RlsIntr  = IerElsi && Oe;
    assign MsIntr   = IerEdssi && (MsrDelta != '0);
    assign IirId    = RlsIntr ? 4'h6 : (RxIntr ? 4'h4 : (ThreIntr ? 4'h2 : (MsIntr ? 4'h0 : 4'h1)));
    assign RbrPop   = ReadRbr && !Dlab && (RxCount != '0);
    assign Loop     = Mcr[4];
    assign FcrWrite = InAccess && PWrite && (PAddr[2] == 1'b0) && PStrb[2];
    assign RxClear  = FcrWrite && ((PWData[16] != FifoEn) || (PWData[16] && PWData[17]));
    assign InValid  = Loop ? ThrWrite : RxValid;
    assign RxFull   = RxCount == (FifoEn ? CNT_W'(RX_DEPTH) : CNT_W'(1));
    assign RxPush   = InValid && (!RxFull || RbrPop || RxClear);
    assign RxOverrun = InValid && RxFull && !RbrPop && !RxClear;
    assign ReadMsr  = InAccess && !PWrite && (PAddr[2:0] == 3'd6);
    assign Lines    = Loop ? {Mcr[3], Mcr[2], Mcr[0], Mcr[1]} : 4'hB;
    assign Change   = {Lines[3] ^ LinesPrev[3], LinesPrev[2] && !Lines[2], Lines[1:0] ^ LinesPrev[1:0]};

    // Keeps the modem status lines of the previous cycle.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
            LinesPrev <= 4'hB;
        else
            LinesPrev <= Lines;
    end

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that a read of the LSR returns the fixed TEMT and THRE bits, the OE bit and the DR bit.
    a_dr: assert property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 3'b000, Oe, (RxCount != '0)})
        else uvm_report_error("SVA_UART", "LSR is not {0,TEMT,THRE,000,OE,DR} with DR = FIFO not empty");
    // Covers an LSR read with the DR bit set or cleared.
    a_dr_cover: cover property (ReadLsr |-> PRData[15:8] == {1'b0, 1'b1, 1'b1, 3'b000, Oe, (RxCount != '0)});

    // Checks that OE is set by a byte that arrives with the RX FIFO full and stays set until an LSR read.
    a_overrun: assert property (1'b1 |=> Oe == ($past(RxOverrun) || ($past(Oe) && !$past(ReadLsr))))
        else uvm_report_error("SVA_UART", "OE does not follow the overrun and the LSR read");
    // Covers an LSR read that clears OE.
    a_overrun_cover: cover property (ReadLsr && Oe ##1 !Oe);
    // Covers an overrun in the cycle of an LSR read.
    c_overrun_at_read: cover property (ReadLsr && RxOverrun);

    // Checks that TxValid pulses once for each THR write and stays low in loopback.
    a_tx_once: assert property (1'b1 |=> TxValid == $past(ThrWrite && !Loop))
        else uvm_report_error("SVA_UART", "TxValid is not one pulse per THR write");
    // Covers a THR write followed by a single TX valid pulse.
    a_tx_once_cover: cover property (ThrWrite && !Loop |=> TxValid ##1 !TxValid);
    // Covers a THR write in loopback that raises no TX valid pulse.
    c_tx_loop: cover property (ThrWrite && Loop |=> !TxValid);

    // Checks that a read of the IIR returns the identification and FIFO-enable bits.
    a_iir_id: assert property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId})
        else uvm_report_error("SVA_UART", "IIR value wrong for the IER / FIFO / ThrePending state");
    // Covers an IIR read with the identification and FIFO-enable bits.
    a_iir_id_cover: cover property (ReadIir |-> PRData[23:16] == {FifoEn, FifoEn, 2'b00, IirId});

    // Checks that the IIR reports the line status ahead of RX data and THRE.
    a_iir_rls: assert property (ReadIir && RlsIntr |-> PRData[19:16] == 4'h6)
        else uvm_report_error("SVA_UART", "IIR does not report the pending line status");
    // Covers an IIR read with the line status, RX data and THRE pending.
    a_iir_rls_cover: cover property (ReadIir && RlsIntr && RxIntr && ThreIntr);

    // Checks that the IIR reports RX data ahead of THRE when both are pending.
    a_iir_prio: assert property (ReadIir && !RlsIntr && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4)
        else uvm_report_error("SVA_UART", "IIR reports THRE while RX data is pending");
    // Covers an IIR read with both RX data and THRE pending.
    a_iir_prio_cover: cover property (ReadIir && !RlsIntr && RxIntr && ThreIntr |-> PRData[19:16] == 4'h4);

    // Checks that reading the IIR with THRE as the source clears the THRE pending bit.
    a_thre_clear: assert property (ReadIir && !RlsIntr && !RxIntr && ThreIntr |=> !ThrePending)
        else uvm_report_error("SVA_UART", "IIR read reporting THRE did not clear ThrePending");
    // Covers an IIR read that clears the THRE pending bit.
    a_thre_clear_cover: cover property (ReadIir && !RlsIntr && !RxIntr && ThreIntr |=> !ThrePending);

    // Checks that Irq equals the line status, RX data, THRE or modem status interrupt.
    a_irq: assert property (Irq == (RlsIntr || RxIntr || ThreIntr || MsIntr))
        else uvm_report_error("SVA_UART", "Irq differs from (ELSI & OE) | (ERBFI & DR) | (ETBEI & ThrePending) | (EDSSI & change)");
    // Covers a cycle with Irq asserted or deasserted.
    a_irq_cover: cover property (Irq == (RlsIntr || RxIntr || ThreIntr || MsIntr));

    // Checks that the RX FIFO count changes by the push and pop of the cycle, outside a clear.
    a_fifo_count: assert property (!RxClear |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)))
        else uvm_report_error("SVA_UART", "RX FIFO count is not old + push - pop");
    // Covers an RX FIFO count update.
    a_fifo_count_cover: cover property (!RxClear |=> RxCount == $past(RxCount) + CNT_W'($past(RxPush)) - CNT_W'($past(RbrPop)));

    // Checks that a clear of the RX FIFO leaves only a byte received in the same cycle.
    a_fifo_clear: assert property (RxClear |=> RxCount == CNT_W'($past(RxPush)))
        else uvm_report_error("SVA_UART", "RX FIFO not cleared by FCR");
    // Covers a clear of a RX FIFO that holds data.
    a_fifo_clear_cover: cover property (RxClear && RxCount != '0);

    // Checks that the single receive register never holds more than one byte.
    a_single: assert property (!FifoEn |-> RxCount <= CNT_W'(1))
        else uvm_report_error("SVA_UART", "more than one byte held with the FIFO disabled");
    // Covers a single-register overrun.
    a_single_cover: cover property (!FifoEn && RxOverrun);

    // Checks that the reserved MCR bits read 0.
    a_mcr_rsvd: assert property (InAccess && !PWrite && PAddr[2] |-> PRData[7:6] == 2'b00)
        else uvm_report_error("SVA_UART", "MCR bits 7:6 do not read 0");
    // Covers a read of the MCR.
    a_mcr_rsvd_cover: cover property (InAccess && !PWrite && PAddr[2]);

    // Checks that a read of the MSR returns the status lines and the change bits.
    a_msr: assert property (ReadMsr |-> PRData[23:16] == {Lines, MsrDelta})
        else uvm_report_error("SVA_UART", "MSR is not {lines, change bits}");
    // Covers an MSR read with a change bit set.
    a_msr_cover: cover property (ReadMsr && MsrDelta != '0);

    // Checks that a change bit is set by a line change and cleared only by an MSR read.
    a_msr_delta: assert property (1'b1 |=> MsrDelta == $past((ReadMsr ? 4'h0 : MsrDelta) | Change))
        else uvm_report_error("SVA_UART", "MSR change bits do not follow the line changes and the MSR read");
    // Covers each change bit set at the same time.
    a_msr_delta_cover: cover property (MsrDelta == 4'hF);

    // Covers the modem status interrupt on the IIR.
    c_iir_ms: cover property (ReadIir && MsIntr && !RlsIntr && !RxIntr && !ThreIntr);

    // Covers a received byte lost with the RX FIFO full.
    c_rx_dropped: cover property (FifoEn && RxOverrun);
    // Covers a byte received in the cycle of an RX FIFO clear.
    c_push_and_clear: cover property (RxPush && RxClear);
    // Covers an RBR pop that makes room for a byte of the same cycle.
    c_pop_makes_room: cover property (RxFull && RbrPop && RxPush);
    // Covers an RX push and an RBR pop in the same cycle.
    c_push_and_pop: cover property (RxPush && RbrPop);
    // Covers an IIR read with RX data and THRE both pending.
    c_thre_rx_both: cover property (ReadIir && RxIntr && ThreIntr);
    // Covers a cycle with Irq high.
    c_irq_high: cover property (Irq);
endmodule

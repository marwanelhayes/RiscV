import uvm_pkg::*;

// Instantiated in ddr5_top and ddr5_trace_top on the request and response queues.
module ddr5_fifo_sva
#(
    parameter int WIDTH = 256
)
(
    input logic             WrClk,
    input logic             WrRst,
    input logic             WrEn,
    input logic [WIDTH-1:0] WrData,
    input logic             Full,
    input logic             RdClk,
    input logic             RdRst,
    input logic             RdEn,
    input logic [WIDTH-1:0] RdData,
    input logic             Empty
);

    // Checks that no word is written to a full queue.
    a_fifo_push_full: assert property (@(posedge WrClk) disable iff ($sampled(WrRst) !== 1'b1) !(WrEn && Full))
        else uvm_report_error("DDR5_FIFO_PUSH_FULL", "write to a full queue");
    // Covers a write to a queue with room.
    a_fifo_push_full_cover: cover property (@(posedge WrClk) disable iff ($sampled(WrRst) !== 1'b1) WrEn && !Full);

    // Checks that no word is taken from an empty queue.
    a_fifo_pop_empty: assert property (@(posedge RdClk) disable iff ($sampled(RdRst) !== 1'b1) !(RdEn && Empty))
        else uvm_report_error("DDR5_FIFO_POP_EMPTY", "read from an empty queue");
    // Covers a read from a queue with a word.
    a_fifo_pop_empty_cover: cover property (@(posedge RdClk) disable iff ($sampled(RdRst) !== 1'b1) RdEn && !Empty);

endmodule

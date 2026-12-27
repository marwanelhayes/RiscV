import uvm_pkg::*;

// Instantiated in ddr5_top and ddr5_trace_top on the queue read ports.
module ddr5_credit_sva
(
    input logic DfiClk,
    input logic rst,
    input logic ReqRdEn,
    input logic ReqEmpty,
    input logic ReqWrite,
    input logic clk,
    input logic RspRdEn,
    input logic RspEmpty
);

    int unsigned Requested;
    int unsigned Taken;

    // Counts the read blocks taken from the request queue.
    always @(posedge DfiClk or negedge rst)
    begin
        if (rst !== 1'b1)
        begin
            Requested <= 0;
        end
        else if ((ReqRdEn === 1'b1) && (ReqEmpty === 1'b0) && (ReqWrite === 1'b0))
        begin
            Requested <= Requested + 1;
        end
    end

    // Counts the read blocks taken from the response queue.
    always @(posedge clk or negedge rst)
    begin
        if (rst !== 1'b1)
        begin
            Taken <= 0;
        end
        else if ((RspRdEn === 1'b1) && (RspEmpty === 1'b0))
        begin
            Taken <= Taken + 1;
        end
    end

    // Checks that at most four read blocks are open.
    a_credit_five: assert property (@(posedge DfiClk) disable iff ($sampled(rst) !== 1'b1)
        ReqRdEn && !ReqEmpty && !ReqWrite |-> (Requested - Taken) < 4)
        else uvm_report_error("DDR5_CREDIT_FIVE", "a fifth read block was requested");
    // Covers a request of the fourth open read block.
    a_credit_five_cover: cover property (@(posedge DfiClk) disable iff ($sampled(rst) !== 1'b1)
        ReqRdEn && !ReqEmpty && !ReqWrite && ((Requested - Taken) == 3));

endmodule

// Instantiated in ddr5_ctrl, ddr5_fifo, ddr5_regs, ddr5_init, ddr5_refresh and ddr5_axi.
module ddr5_sync
#(
    parameter int WIDTH = 1
)
(
    input  logic             Clk,
    input  logic             Rst,
    input  logic [WIDTH-1:0] In,
    output logic [WIDTH-1:0] Out
);

    logic [WIDTH-1:0] Meta;

    // Takes the asynchronous bits through two flip-flops.
    always_ff @(posedge Clk or negedge Rst)
    begin
        if (!Rst)
        begin
            Meta <= '0;
            Out  <= '0;
        end
        else
        begin
            Meta <= In;
            Out  <= Meta;
        end
    end

endmodule

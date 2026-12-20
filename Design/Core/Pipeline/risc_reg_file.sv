import shared_pkg::*;

// Instantiated in decode_stage as RF.
module risc_reg_file
#(
    parameter int DATA_WIDTH = 32
)
(
    input clk,
    input rst,

    input gpr_t Rs1,Rs2,Rd,
    input signed [DATA_WIDTH-1:0] WData,
    input WE,

    output logic signed [DATA_WIDTH-1:0] RD1,
    output logic signed [DATA_WIDTH-1:0] RD2
);
    risc_mem  #(.DATA_WIDTH(DATA_WIDTH)) M1
    (
      .clk(clk),
      .rst(rst),
      .Rs1(Rs1),
      .Rs2(Rs2),
      .Rd(Rd),
      .WData(WData),
      .WE(WE),
      .RD1(RD1),
      .RD2(RD2)  
    );

endmodule
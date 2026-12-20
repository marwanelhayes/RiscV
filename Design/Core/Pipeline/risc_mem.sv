import shared_pkg::*;

// Instantiated in risc_reg_file as M1.
module risc_mem
#(
    parameter int DATA_WIDTH = 32
)
(
    input clk,
    input rst,

    input gpr_t Rs1,
    input gpr_t Rs2,
    input gpr_t Rd,
    input signed [DATA_WIDTH-1:0] WData,
    input WE,

    output logic signed [DATA_WIDTH-1:0] RD1,
    output logic signed [DATA_WIDTH-1:0] RD2
);
    logic [DATA_WIDTH-1:0] mem [32];

    // Reads two registers combinationally.
    always_comb
    begin
        RD1 = mem[Rs1];
        RD2 = mem[Rs2];
    end

    // Writes the destination register on the falling clock edge when WE is set and the destination is not x0, and clears all registers on reset.
    always_ff @(negedge clk or negedge rst) 
    begin
        if (!rst) 
        begin
            foreach(mem[i]) 
                mem[i] <= '0;
        end
        else if (WE && (Rd != zero))
        begin
            mem[Rd] <= WData;
        end
    end

endmodule
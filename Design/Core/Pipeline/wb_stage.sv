import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_processor as WriteBack and in writeback_top as DUT.
module wb_stage
#(
    parameter int DATA_WIDTH = 32,
    parameter logic [63:0] RESET_VECTOR = 64'h0
) 
(
    input clk,
    input rst,

    input PCSrcE,
    input [DATA_WIDTH-1:0] PCBranchE,

    input StallF,
    input [DATA_WIDTH-1:0] PCPlus4F,

    input memwb_t MemWbW,

    input logic [DATA_WIDTH-1:0] CsrOutPC,
    input logic TrapIsSet,

    output logic [DATA_WIDTH-1:0] ResultW,
    output logic [DATA_WIDTH-1:0] PCF
);

    logic unused_memwb;

    // Collects the unread pipeline register members.
    always_comb
    begin
        unused_memwb = ^{MemWbW.ValidW, MemWbW.RegWriteW, MemWbW.RdW, MemWbW.RdFW, MemWbW.FPUOutW,
                         MemWbW.MoveOperationW, MemWbW.FPURegWriteW};
    end

    // Selects the write-back data from the ALU, memory, CSR or PC plus 4.
    always_comb
    begin
        ResultW = '0;
        // Selects the source of the write-back data by SelectorW.
        case(MemWbW.SelectorW)
            ALUToReg: ResultW = MemWbW.ALUOutW;
            MemToReg: ResultW = MemWbW.ReadDataW;
            CSRToReg: ResultW = MemWbW.CsrOutW;
            PCToReg : ResultW = MemWbW.PCPlus4W;
        endcase
    end

    // Updates the PC register from the reset vector, the trap target, the branch target or PC plus 4.
    always_ff @(posedge clk or negedge rst) 
    begin
        if(!rst)
        begin
            PCF <= DATA_WIDTH'(RESET_VECTOR);
        end
        else if(TrapIsSet)
        begin
            PCF <= CsrOutPC;
        end
        else if(PCSrcE)
        begin
            PCF <= PCBranchE;
        end
        else if(!StallF)
        begin
            PCF <= PCPlus4F;
        end
    end
endmodule
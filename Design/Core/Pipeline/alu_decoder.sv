import shared_pkg::*;

// Instantiated in risc_control_unit as aludec.
module alu_decoder
#(
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int DATA_WIDTH = 32
)
(
    input [2:0] funct3,
    input [6:0] funct7,
    input [ALU_SUB_CONTROL_WIDTH-1:0] ALUControl,
    input WordOp,

    output alu_operation_t ALUControlD,
    output logic Illegal
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    logic Unsign;
    logic [6:0] ShiftFunct7;

    // Detects the unsigned compare funct3 and clears the shift funct7 low bit for RV64 non-word shifts.
    always_comb
    begin
        Unsign = funct3[2] & funct3[1];
        if(IS_RV64 && !WordOp)
            ShiftFunct7 = {funct7[6:1], 1'b0};
        else
            ShiftFunct7 = funct7;
    end

    // Decodes the ALU operation from ALUControl, funct3 and funct7 and flags illegal encodings.
    always_comb
    begin
        ALUControlD = ADD;
        Illegal = 1'b0;
        // Selects the decode path by ALUControl: branch compare, immediate operation or register operation.
        case(ALUControl)
            2'b00: begin
                        if(Unsign)
                            ALUControlD = SLTU;
                        else
                            ALUControlD = SUB;
                    end
            2'b01: begin
                        // Selects the immediate ALU operation from funct3, with shift encodings checked against funct7.
                        case(funct3)
                            3'b000: ALUControlD = ADD;
                            3'b001: begin
                                        ALUControlD = SLL;
                                        Illegal = (ShiftFunct7 != 7'b000_0000);
                                    end
                            3'b101: begin
                                        if(ShiftFunct7 == 7'b000_0000)
                                            ALUControlD = SRL;
                                        else if(ShiftFunct7 == 7'b010_0000)
                                            ALUControlD = SRA;
                                        else
                                            Illegal = 1'b1;
                                    end
                            3'b010: ALUControlD = SLT;
                            3'b011: ALUControlD = SLTU;
                            3'b100: ALUControlD = XOR;
                            3'b110: ALUControlD = OR;
                            3'b111: ALUControlD = AND;
                        endcase
                        if(WordOp && (funct3 != 3'b000) && (funct3 != 3'b001) && (funct3 != 3'b101))
                            Illegal = 1'b1;
                    end
            2'b10: begin
                        if(funct7 == 7'b000_0000)
                        begin
                            // Selects the base integer register operation from funct3.
                            case(funct3)
                                3'b000: ALUControlD = ADD;
                                3'b001: ALUControlD = SLL;
                                3'b010: ALUControlD = SLT;
                                3'b011: ALUControlD = SLTU;
                                3'b100: ALUControlD = XOR;
                                3'b101: ALUControlD = SRL;
                                3'b110: ALUControlD = OR;
                                3'b111: ALUControlD = AND;
                            endcase
                            if(WordOp && (funct3 != 3'b000) && (funct3 != 3'b001) && (funct3 != 3'b101))
                                Illegal = 1'b1;
                        end
                        else if(funct7 == 7'b010_0000)
                        begin
                            // Selects SUB or SRA from funct3 for funct7 0100000.
                            case(funct3)
                                3'b000: ALUControlD = SUB;
                                3'b101: ALUControlD = SRA;
                                default: Illegal = 1'b1;
                            endcase
                        end
                        else if(funct7 == 7'b000_0001)
                        begin
                            // Selects the multiply or divide operation from funct3.
                            case(funct3)
                                3'b000: ALUControlD = MUL;
                                3'b001: ALUControlD = MULH;
                                3'b010: ALUControlD = MULHSU;
                                3'b011: ALUControlD = MULHU;
                                3'b100: ALUControlD = DIV;
                                3'b101: ALUControlD = DIVU;
                                3'b110: ALUControlD = REM;
                                3'b111: ALUControlD = REMU;
                            endcase
                            if(WordOp && (funct3 inside {3'b001, 3'b010, 3'b011}))
                                Illegal = 1'b1;
                        end
                        else
                        begin
                            Illegal = 1'b1;
                        end
                    end
            default: ALUControlD = ADD;
        endcase
    end
endmodule

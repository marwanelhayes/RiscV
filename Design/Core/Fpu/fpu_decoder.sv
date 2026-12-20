
import shared_pkg::*;

// Instantiated in risc_control_unit as fpudec.
module fpu_decoder
#(
    parameter int DATA_WIDTH = 32
)
(
    input [2:0] funct3,
    input [6:0] funct7,
    input [4:0] Rs2,
    input opcode_t Opcode,
    input [2:0] Frm,

    output fpu_operation_t FPUControlD,
    output flp_t FmtD,
    output move_operation_t MoveOperationD,
    output logic FPURegWriteD,
    output logic Write,
    output logic FPUValidD
);

    logic UsesRoundMode;
    logic RoundModeReserved;
    logic [1:0] Fmt;
    logic [4:0] Funct5;
    logic FmtDouble;
    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    // Decodes the floating-point opcode, funct7 and register fields into the FPU operation, register write and move controls.
    always_comb
    begin
        FPUControlD = NOOPERATION;
        MoveOperationD = FPUToFPU; 
        FPURegWriteD = 1'b0;
        Write = 1'b0;
        Fmt = funct7[1:0];
        Funct5 = funct7[6:2];
        FmtDouble = (Fmt == 2'b01);
        FmtD = SINGLE;
        if(FmtDouble)
            FmtD = DOUBLE;

        if((Opcode inside {FMADD, FMSUB, FNMSUB, FNMADD}) && !Fmt[1])
        begin
            FPURegWriteD = 1'b1;
            // Selects the fused multiply-add form from the opcode.
            case(Opcode)
                FMADD:   FPUControlD = FMADD_S;
                FMSUB:   FPUControlD = FMSUB_S;
                FNMSUB:  FPUControlD = FNMSUB_S;
                default: FPUControlD = FNMADD_S;
            endcase
        end

        if((Opcode == FLOATING_PT) && !Fmt[1])
        begin
            // Decodes the operation; the fmt field selects S or D.
            case(Funct5)
                5'b01000: begin
                                if((Fmt == 2'b00) && (Rs2 == 5'b00001))
                                begin
                                    FPUControlD = FCVT_S_D;
                                    FPURegWriteD = 1'b1;
                                end
                                if(FmtDouble && (Rs2 == 5'b00000))
                                begin
                                    FPUControlD = FCVT_D_S;
                                    FPURegWriteD = 1'b1;
                                end
                            end

                5'b00000: begin
                                FPUControlD = FADD_S;
                                FPURegWriteD = 1'b1;
                            end

                5'b00001: begin
                                FPUControlD = FSUB_S;
                                FPURegWriteD = 1'b1;
                            end

                5'b00010: begin
                                FPUControlD = FMUL_S;
                                FPURegWriteD = 1'b1;
                            end

                5'b00011: begin
                                FPUControlD = FDIV_S;
                                FPURegWriteD = 1'b1;
                            end

                5'b01011: begin
                                if(Rs2 == 5'b00000)
                                begin
                                    FPUControlD = FSQRT_S;
                                    FPURegWriteD = 1'b1;
                                end
                            end

                5'b00100: begin
                                // Selects the sign-injection operation from funct3.
                                case(funct3)
                                    3'b000: begin
                                                FPUControlD = FSGNJ_S;
                                                FPURegWriteD = 1'b1;
                                            end
                                    3'b001: begin
                                                FPUControlD = FSGNJN_S;
                                                FPURegWriteD = 1'b1;
                                            end
                                    3'b010: begin
                                                FPUControlD = FSGNJX_S;
                                                FPURegWriteD = 1'b1;
                                            end
                                    default: begin
                                             end
                                endcase
                            end

                5'b00101: begin
                                // Selects FMIN or FMAX from funct3.
                                case(funct3)
                                    3'b000: begin
                                                FPUControlD = FMIN_S;
                                                FPURegWriteD = 1'b1;
                                            end
                                    3'b001: begin
                                                FPUControlD = FMAX_S;
                                                FPURegWriteD = 1'b1;
                                            end
                                    default: begin
                                             end
                                endcase
                            end

                5'b11000: begin
                                // Selects the float to integer conversion by the rs2 field.
                                case(Rs2)
                                    5'b00000: begin
                                                FPUControlD = FCVT_W_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;
                                            end
                                    5'b00001: begin
                                                FPUControlD = FCVT_WU_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;
                                            end
                                    5'b00010: begin
                                                if(IS_RV64)
                                                begin
                                                    FPUControlD = FCVT_L_S;
                                                    MoveOperationD = FPUToReg;
                                                    Write = 1'b1;
                                                end
                                            end
                                    5'b00011: begin
                                                if(IS_RV64)
                                                begin
                                                    FPUControlD = FCVT_LU_S;
                                                    MoveOperationD = FPUToReg;
                                                    Write = 1'b1;
                                                end
                                            end
                                    default: begin
                                             end
                                endcase
                            end

                5'b11100: begin
                                if(Rs2 == 5'b00000)
                                begin
                                    // Selects FMV.X.W or FCLASS from funct3.
                                    case(funct3)
                                        3'b000: begin
                                                    if(!FmtDouble || IS_RV64)
                                                    begin
                                                        MoveOperationD = FPUToReg;
                                                        Write = 1'b1;
                                                        FPUControlD = FMV_X_S;
                                                    end
                                                end
                                        3'b001: begin
                                                    FPUControlD = FCLASS_S;
                                                    MoveOperationD = FPUToReg;
                                                    Write = 1'b1;
                                                end
                                        default: begin
                                                 end
                                    endcase
                                end
                            end

                5'b10100: begin
                                // Selects the comparison FEQ, FLT or FLE from funct3.
                                case(funct3)
                                    3'b010: begin
                                                FPUControlD = FEQ_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;
                                            end
                                    3'b001: begin
                                                FPUControlD = FLT_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;
                                            end
                                    3'b000: begin
                                                FPUControlD = FLE_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;
                                            end
                                    default: begin
                                             end
                                endcase
                            end

                5'b11010: begin
                                MoveOperationD = RegToFPU;
                                // Selects the integer to float conversion by the rs2 field.
                                case(Rs2)
                                    5'b00000: begin
                                                FPUControlD = FCVT_S_W;
                                                FPURegWriteD = 1'b1;
                                            end
                                    5'b00001: begin
                                                FPUControlD = FCVT_S_WU;
                                                FPURegWriteD = 1'b1;
                                            end
                                    5'b00010: begin
                                                if(IS_RV64)
                                                begin
                                                    FPUControlD = FCVT_S_L;
                                                    FPURegWriteD = 1'b1;
                                                end
                                            end
                                    5'b00011: begin
                                                if(IS_RV64)
                                                begin
                                                    FPUControlD = FCVT_S_LU;
                                                    FPURegWriteD = 1'b1;
                                                end
                                            end
                                    default: begin
                                             end
                                endcase
                            end

                5'b11110: begin 
                                if((Rs2 == 5'b00000) && (funct3 == 3'b000) && (!FmtDouble || IS_RV64))
                                begin
                                    FPUControlD = FMV_S_X;
                                    MoveOperationD = RegToFPU;
                                    FPURegWriteD = 1'b1;
                                end
                            end
                default: begin
                         end
            endcase
        end
    end

    // Flags operations that use the rounding mode and a reserved rounding-mode encoding.
    always_comb
    begin
        UsesRoundMode = (FPUControlD inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S,
                                             FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S,
                                             FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S,
                                             FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU,
                                             FCVT_S_D, FCVT_D_S});
        RoundModeReserved = (funct3 inside {3'b101, 3'b110}) ||
                            ((funct3 == 3'b111) && (Frm inside {3'b101, 3'b110, 3'b111}));
    end

    // Marks the decoded operation valid unless the rounding mode is reserved.
    always_comb
    begin
        FPUValidD = (FPURegWriteD || Write) && !(UsesRoundMode && RoundModeReserved);
    end
endmodule : fpu_decoder

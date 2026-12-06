// =============================================================================
// fpu_decoder.sv
// -----------------------------------------------------------------------------
// FPU instruction decoder for RISC-V processor.
//
// Responsibilities:
//   - Decode RISC-V floating-point instructions (F, single precision; RV64 adds FCVT.L/LU)
//   - Generate FPU operation type
//   - Handle move operations between GPR and FPR
//   - Generate FPR / GPR write enables (compares and FCLASS write the GPR)
//   - Flag unknown encodings and reserved rounding modes (FPUValidD = 0)
//
// Supported operations:
//   - Arithmetic: FADD.S, FSUB.S, FMUL.S, FDIV.S, FSQRT.S
//   - Sign manipulation: FSGNJ.S, FSGNJN.S, FSGNJX.S
//   - Min/Max: FMIN.S, FMAX.S
//   - Compare: FEQ.S, FLT.S, FLE.S, FCLASS.S
//   - Fused multiply-add: FMADD.S, FMSUB.S, FNMSUB.S, FNMADD.S (fmt = S only)
//   - Conversion: FCVT.W.S, FCVT.WU.S, FCVT.S.W, FCVT.S.WU, FCVT.L.S, FCVT.LU.S, FCVT.S.L, FCVT.S.LU (RV64 only for L/LU)
//   - Move: FMV.X.W, FMV.W.X
// =============================================================================
/*
Instruction encoding reference:
0000000   rs2     rs1     rm      rd  1010011 FADD.S
0000100   rs2     rs1     rm      rd  1010011 FSUB.S
0001000   rs2     rs1     rm      rd  1010011 FMUL.S
0001100   rs2     rs1     rm      rd  1010011 FDIV.S
0101100   00000   rs1     rm      rd  1010011 FSQRT.S
0010000   rs2     rs1     000     rd  1010011 FSGNJ.S
0010000   rs2     rs1     001     rd  1010011 FSGNJN.S
0010000   rs2     rs1     010     rd  1010011 FSGNJX.S
0010100   rs2     rs1     000     rd  1010011 FMIN.S
0010100   rs2     rs1     001     rd  1010011 FMAX.S
1100000   00000   rs1     rm      rd  1010011 FCVT.W.S
1100000   00001   rs1     rm      rd  1010011 FCVT.WU.S
1110000   00000   rs1     000     rd  1010011 FMV.X.W
1010000   rs2     rs1     010     rd  1010011 FEQ.S
1010000   rs2     rs1     001     rd  1010011 FLT.S
1010000   rs2     rs1     000     rd  1010011 FLE.S
1110000   00000   rs1     001     rd  1010011 FCLASS.S
1101000   00000   rs1     rm      rd  1010011 FCVT.S.W
1101000   00001   rs1     rm      rd  1010011 FCVT.S.WU
1100000   00010   rs1     rm      rd  1010011 FCVT.L.S   (RV64)
1100000   00011   rs1     rm      rd  1010011 FCVT.LU.S  (RV64)
1101000   00010   rs1     rm      rd  1010011 FCVT.S.L   (RV64)
1101000   00011   rs1     rm      rd  1010011 FCVT.S.LU  (RV64)
rs3   00  rs2     rs1     rm      rd  1000011 FMADD.S   (opcodes 1000011/1000111/1001011/1001111 = FMADD/FMSUB/FNMSUB/FNMADD)
1111000   00000   rs1     000     rd  1010011 FMV.W.X
*/

import shared_pkg::*;

module fpu_decoder
#(
    parameter int DATA_WIDTH = 32               // XLEN: 32 or 64
)
(
    // ─── Instruction fields ───────────────────────────────────────────────────
    input [2:0] funct3,             // Function field 3
    input [6:0] funct7,             // Function field 7
    input [4:0] Rs2,                // Source register 2 (for conversion)
    input opcode_t Opcode,          // Major opcode (OP-FP or one of the fused multiply-add opcodes)
    input [2:0] Frm,                // Dynamic rounding mode (fcsr.frm)

    // ─── Outputs ───────────────────────────────────────────────────────────────
    output fpu_operation_t FPUControlD,        // FPU operation type
    output move_operation_t MoveOperationD,    // GPR/FPR move type
    output logic FPURegWriteD,                 // FPR write enable
    output logic Write,                       // GPR write enable (for moves)
    output logic FPUValidD                     // Valid FPU operation flag
);

    // ─── Internal wires ───────────────────────────────────────────────────────
    logic UsesRoundMode;                       // Operation has an rm field
    logic RoundModeReserved;                   // rm is a reserved encoding
    logic [1:0] Fmt;                           // Floating-point format field, funct7[1:0] (Unpriv §20.6)
    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    // ─── FPU operation decoding ──────────────────────────────────────────────
    always_comb
    begin
        FPUControlD = NOOPERATION;
        MoveOperationD = FPUToFPU; 
        FPURegWriteD = 1'b0;
        Write = 1'b0;
        Fmt = funct7[1:0];

        // Fused multiply-add: only fmt = S (2'b00) is implemented; D, H and Q are illegal (Unpriv §20.6).
        if((Opcode inside {FMADD, FMSUB, FNMSUB, FNMADD}) && (Fmt == 2'b00))
        begin
            FPURegWriteD = 1'b1;
            case(Opcode)
                FMADD:   FPUControlD = FMADD_S;
                FMSUB:   FPUControlD = FMSUB_S;
                FNMSUB:  FPUControlD = FNMSUB_S;
                default: FPUControlD = FNMADD_S;
            endcase
        end

        if(Opcode == FLOATING_PT)
        begin
            case(funct7)
                // ── Floating-point addition ───────────────────────────────────
                7'b0000000: begin
                                FPUControlD = FADD_S;
                                FPURegWriteD = 1'b1;
                            end

                // ── Floating-point subtraction ────────────────────────────────
                7'b0000100: begin
                                FPUControlD = FSUB_S;
                                FPURegWriteD = 1'b1;
                            end

                // ── Floating-point multiplication ─────────────────────────────
                7'b0001000: begin
                                FPUControlD = FMUL_S;
                                FPURegWriteD = 1'b1;
                            end

                // ── Floating-point division ───────────────────────────────────
                7'b0001100: begin
                                FPUControlD = FDIV_S;
                                FPURegWriteD = 1'b1;
                            end

                // ── Floating-point square root ────────────────────────────────
                7'b0101100: begin
                                if(Rs2 == 5'b00000)
                                begin
                                    FPUControlD = FSQRT_S;
                                    FPURegWriteD = 1'b1;
                                end
                            end

                // ── Sign manipulation ────────────────────────────────────────
                7'b0010000: begin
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
                                                // illegal: keep the safe defaults
                                             end
                                endcase
                            end

                // ── Min/Max operations ────────────────────────────────────────
                7'b0010100: begin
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
                                                // illegal: keep the safe defaults
                                             end
                                endcase
                            end

                // ── Integer conversion (FP to integer) ────────────────────────
                7'b1100000: begin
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
                                                // illegal: keep the safe defaults
                                             end
                                endcase
                            end

                // ── Move from FPR (to GPR) / classification ───────────────────
                7'b1110000: begin
                                if(Rs2 == 5'b00000)
                                begin
                                    case(funct3)
                                        3'b000: begin
                                                    MoveOperationD = FPUToReg;
                                                    Write = 1'b1; 
                                                    FPUControlD = FMV_X_S;
                                                end
                                        3'b001: begin
                                                    FPUControlD = FCLASS_S;
                                                    MoveOperationD = FPUToReg;
                                                    Write = 1'b1;    // FCLASS writes the integer rd
                                                end
                                        default: begin
                                                    // illegal: keep the safe defaults
                                                 end
                                    endcase
                                end
                            end

                // ── Comparison operations ──────────────────────────────────────
                7'b1010000: begin
                                case(funct3)
                                    3'b010: begin
                                                FPUControlD = FEQ_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;    // Compares write the integer rd
                                            end
                                    3'b001: begin
                                                FPUControlD = FLT_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;    // Compares write the integer rd
                                            end
                                    3'b000: begin
                                                FPUControlD = FLE_S;
                                                MoveOperationD = FPUToReg;
                                                Write = 1'b1;    // Compares write the integer rd
                                            end
                                    default: begin
                                                // illegal: keep the safe defaults
                                             end
                                endcase
                            end

                // ── Integer conversion (integer to FP) ────────────────────────
                7'b1101000: begin
                                MoveOperationD = RegToFPU;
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
                                                // illegal: keep the safe defaults
                                             end
                                endcase
                            end

                // ── Move to FPR (from GPR) ───────────────────────────────────
                7'b1111000: begin 
                                if((Rs2 == 5'b00000) && (funct3 == 3'b000))
                                begin
                                    FPUControlD = FMV_S_X;
                                    MoveOperationD = RegToFPU;
                                    FPURegWriteD = 1'b1;
                                end
                            end
                default: begin
                            // illegal: keep the safe defaults
                         end
            endcase
        end
    end

    // ─── Rounding-mode check ────────────────────────────────────────────────
    // Operations with an rm field reject the reserved static encodings 101 and 110, and the
    // dynamic encoding 111 when fcsr.frm holds a reserved value (Unpriv §20.2).
    always_comb
    begin
        UsesRoundMode = (FPUControlD inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S,
                                             FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S,
                                             FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S,
                                             FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU});
        RoundModeReserved = (funct3 inside {3'b101, 3'b110}) ||
                            ((funct3 == 3'b111) && (Frm inside {3'b101, 3'b110, 3'b111}));
    end

    // ─── Valid FPU operation flag ───────────────────────────────────────────
    // An FP-opcode instruction that is not valid here is an illegal instruction.
    always_comb
    begin
        FPUValidD = (FPURegWriteD || Write) && !(UsesRoundMode && RoundModeReserved);
    end
endmodule : fpu_decoder

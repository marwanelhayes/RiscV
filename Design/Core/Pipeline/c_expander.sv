// =============================================================================
// c_expander.sv
// -----------------------------------------------------------------------------
// RVC (C extension) instruction expander for RISC-V processor.
//
// Responsibilities:
//   - Expand a 16-bit compressed parcel to its 32-bit base-ISA equivalent
//     (Unpriv, "C" Standard Extension, RVC Instruction Set Listings)
//   - HINT encodings expand to the same computational instruction
//   - Reserved and illegal encodings expand to 32'h0000_0000
//   - RV32: C.FLW/C.FSW/C.FLWSP/C.FSWSP and C.JAL; RV64: C.LD/C.SD/C.LDSP/
//     C.SDSP/C.ADDIW/C.SUBW/C.ADDW. C.FLD/C.FSD/C.FLDSP/C.FSDSP are illegal
//     (no D extension).
//   - Purely combinational
// =============================================================================
module c_expander
#(
    parameter int DATA_WIDTH  = 32,     // XLEN (32 or 64)
    parameter int INSTR_W = 32
)
(
    // ─── Input ─────────────────────────────────────────────────────────────────
    input  logic [15:0]            Parcel,      // Compressed parcel, Parcel[1:0] != 2'b11

    // ─── Output ───────────────────────────────────────────────────────────────
    output logic [INSTR_W-1:0] Expanded     // 32-bit instruction, 0 if reserved/illegal
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    // ─── Named fields (Unpriv, RVC instruction formats) ───────────────────────
    logic [1:0]  Quadrant;
    logic [2:0]  Funct3;
    logic        Bit12;         // Parcel[12]: funct4[0] / immediate sign
    logic [1:0]  Funct2;        // Parcel[11:10]: CB-format funct2
    logic [1:0]  Funct2Lo;      // Parcel[6:5]: CA-format funct2
    logic [4:0]  RdRs1;
    logic [4:0]  Rs2;
    logic [4:0]  RdP;           // rd' / rs2'
    logic [4:0]  Rs1P;          // rs1' / rd' (CB, CA)
    logic [5:0]  Shamt;
    logic [11:0] ImmI;          // C.ADDI/C.LI/C.ANDI/C.ADDIW, sign-extended
    logic [11:0] Nzuimm4spn;    // C.ADDI4SPN
    logic [11:0] Nzimm16sp;     // C.ADDI16SP, sign-extended
    logic [19:0] NzimmLui;      // C.LUI, sign-extended
    logic [11:0] UimmW;         // C.LW/C.SW/C.FLW/C.FSW
    logic [11:0] UimmD;         // C.LD/C.SD
    logic [11:0] UimmLwsp;      // C.LWSP/C.FLWSP
    logic [11:0] UimmLdsp;      // C.LDSP
    logic [11:0] UimmSwsp;      // C.SWSP/C.FSWSP
    logic [11:0] UimmSdsp;      // C.SDSP
    logic [20:1] JImm;          // C.J/C.JAL offset[20:1], sign-extended (offsets are multiples of 2)
    logic [12:1] BImm;          // C.BEQZ/C.BNEZ offset[12:1], sign-extended (offsets are multiples of 2)

    always_comb
    begin
        Quadrant   = Parcel[1:0];
        Funct3     = Parcel[15:13];
        Bit12      = Parcel[12];
        Funct2     = Parcel[11:10];
        Funct2Lo   = Parcel[6:5];
        RdRs1      = Parcel[11:7];
        Rs2        = Parcel[6:2];
        RdP        = {2'b01, Parcel[4:2]};
        Rs1P       = {2'b01, Parcel[9:7]};
        Shamt      = {Parcel[12], Parcel[6:2]};
        ImmI       = {{7{Parcel[12]}}, Parcel[6:2]};
        Nzuimm4spn = {2'b00, Parcel[10:7], Parcel[12:11], Parcel[5], Parcel[6], 2'b00};
        Nzimm16sp  = {{3{Parcel[12]}}, Parcel[4:3], Parcel[5], Parcel[2], Parcel[6], 4'b0000};
        NzimmLui   = {{15{Parcel[12]}}, Parcel[6:2]};
        UimmW      = {5'b00000, Parcel[5], Parcel[12:10], Parcel[6], 2'b00};
        UimmD      = {4'b0000, Parcel[6:5], Parcel[12:10], 3'b000};
        UimmLwsp   = {4'b0000, Parcel[3:2], Parcel[12], Parcel[6:4], 2'b00};
        UimmLdsp   = {3'b000, Parcel[4:2], Parcel[12], Parcel[6:5], 3'b000};
        UimmSwsp   = {4'b0000, Parcel[8:7], Parcel[12:9], 2'b00};
        UimmSdsp   = {3'b000, Parcel[9:7], Parcel[12:10], 3'b000};
        JImm       = {{9{Parcel[12]}}, Parcel[12], Parcel[8], Parcel[10:9], Parcel[6],
                      Parcel[7], Parcel[2], Parcel[11], Parcel[5:3]};
        BImm       = {{4{Parcel[12]}}, Parcel[12], Parcel[6:5], Parcel[2], Parcel[11:10],
                      Parcel[4:3]};
    end

    // ─── Expansion ─────────────────────────────────────────────────────────────
    always_comb
    begin
        Expanded = 32'h0000_0000;

        case (Quadrant)
            // ── Quadrant 0 ────────────────────────────────────────────────────
            2'b00:
            begin
                case (Funct3)
                    3'b000:     // C.ADDI4SPN -> addi rd', x2, nzuimm  (nzuimm = 0 reserved)
                    begin
                        if (Nzuimm4spn != 12'h000)
                        begin
                            Expanded = {Nzuimm4spn, 5'd2, 3'b000, RdP, 7'h13};
                        end
                    end
                    3'b010:     // C.LW -> lw rd', uimm(rs1')
                    begin
                        Expanded = {UimmW, Rs1P, 3'b010, RdP, 7'h03};
                    end
                    3'b011:
                    begin
                        if (IS_RV64)    // C.LD -> ld rd', uimm(rs1')
                        begin
                            Expanded = {UimmD, Rs1P, 3'b011, RdP, 7'h03};
                        end
                        else            // C.FLW -> flw rd', uimm(rs1')
                        begin
                            Expanded = {UimmW, Rs1P, 3'b010, RdP, 7'h07};
                        end
                    end
                    3'b110:     // C.SW -> sw rs2', uimm(rs1')
                    begin
                        Expanded = {UimmW[11:5], RdP, Rs1P, 3'b010, UimmW[4:0], 7'h23};
                    end
                    3'b111:
                    begin
                        if (IS_RV64)    // C.SD -> sd rs2', uimm(rs1')
                        begin
                            Expanded = {UimmD[11:5], RdP, Rs1P, 3'b011, UimmD[4:0], 7'h23};
                        end
                        else            // C.FSW -> fsw rs2', uimm(rs1')
                        begin
                            Expanded = {UimmW[11:5], RdP, Rs1P, 3'b010, UimmW[4:0], 7'h27};
                        end
                    end
                    default:    // 001 C.FLD, 100 reserved, 101 C.FSD: illegal
                    begin
                        Expanded = 32'h0000_0000;
                    end
                endcase
            end

            // ── Quadrant 1 ────────────────────────────────────────────────────
            2'b01:
            begin
                case (Funct3)
                    3'b000:     // C.ADDI / C.NOP / HINT -> addi rd, rd, imm
                    begin
                        Expanded = {ImmI, RdRs1, 3'b000, RdRs1, 7'h13};
                    end
                    3'b001:
                    begin
                        if (IS_RV64)    // C.ADDIW -> addiw rd, rd, imm  (rd = 0 reserved)
                        begin
                            if (RdRs1 != 5'd0)
                            begin
                                Expanded = {ImmI, RdRs1, 3'b000, RdRs1, 7'h1B};
                            end
                        end
                        else            // C.JAL -> jal x1, offset
                        begin
                            Expanded = {JImm[20], JImm[10:1], JImm[11], JImm[19:12], 5'd1, 7'h6F};
                        end
                    end
                    3'b010:     // C.LI / HINT (rd = 0) -> addi rd, x0, imm
                    begin
                        Expanded = {ImmI, 5'd0, 3'b000, RdRs1, 7'h13};
                    end
                    3'b011:
                    begin
                        if (RdRs1 == 5'd2)  // C.ADDI16SP -> addi x2, x2, nzimm  (nzimm = 0 reserved)
                        begin
                            if (Nzimm16sp != 12'h000)
                            begin
                                Expanded = {Nzimm16sp, 5'd2, 3'b000, 5'd2, 7'h13};
                            end
                        end
                        else                // C.LUI / HINT (rd = 0) -> lui rd, nzimm  (nzimm = 0 reserved)
                        begin
                            if (NzimmLui != 20'h00000)
                            begin
                                Expanded = {NzimmLui, RdRs1, 7'h37};
                            end
                        end
                    end
                    3'b100:
                    begin
                        case (Funct2)
                            2'b00:      // C.SRLI -> srli rd', rd', shamt  (RV32 shamt[5] = 1 reserved)
                            begin
                                if (IS_RV64 || !Shamt[5])
                                begin
                                    Expanded = {6'b000000, Shamt, Rs1P, 3'b101, Rs1P, 7'h13};
                                end
                            end
                            2'b01:      // C.SRAI -> srai rd', rd', shamt  (RV32 shamt[5] = 1 reserved)
                            begin
                                if (IS_RV64 || !Shamt[5])
                                begin
                                    Expanded = {6'b010000, Shamt, Rs1P, 3'b101, Rs1P, 7'h13};
                                end
                            end
                            2'b10:      // C.ANDI -> andi rd', rd', imm
                            begin
                                Expanded = {ImmI, Rs1P, 3'b111, Rs1P, 7'h13};
                            end
                            default:    // 2'b11: register-register ALU group
                            begin
                                case ({Bit12, Funct2Lo})
                                    3'b000:     // C.SUB
                                    begin
                                        Expanded = {7'b0100000, RdP, Rs1P, 3'b000, Rs1P, 7'h33};
                                    end
                                    3'b001:     // C.XOR
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b100, Rs1P, 7'h33};
                                    end
                                    3'b010:     // C.OR
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b110, Rs1P, 7'h33};
                                    end
                                    3'b011:     // C.AND
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b111, Rs1P, 7'h33};
                                    end
                                    3'b100:     // C.SUBW (RV64 only)
                                    begin
                                        if (IS_RV64)
                                        begin
                                            Expanded = {7'b0100000, RdP, Rs1P, 3'b000, Rs1P, 7'h3B};
                                        end
                                    end
                                    3'b101:     // C.ADDW (RV64 only)
                                    begin
                                        if (IS_RV64)
                                        begin
                                            Expanded = {7'b0000000, RdP, Rs1P, 3'b000, Rs1P, 7'h3B};
                                        end
                                    end
                                    default:    // 110, 111 reserved
                                    begin
                                        Expanded = 32'h0000_0000;
                                    end
                                endcase
                            end
                        endcase
                    end
                    3'b101:     // C.J -> jal x0, offset
                    begin
                        Expanded = {JImm[20], JImm[10:1], JImm[11], JImm[19:12], 5'd0, 7'h6F};
                    end
                    3'b110:     // C.BEQZ -> beq rs1', x0, offset
                    begin
                        Expanded = {BImm[12], BImm[10:5], 5'd0, Rs1P, 3'b000, BImm[4:1], BImm[11], 7'h63};
                    end
                    default:    // 3'b111 C.BNEZ -> bne rs1', x0, offset
                    begin
                        Expanded = {BImm[12], BImm[10:5], 5'd0, Rs1P, 3'b001, BImm[4:1], BImm[11], 7'h63};
                    end
                endcase
            end

            // ── Quadrant 2 ────────────────────────────────────────────────────
            2'b10:
            begin
                case (Funct3)
                    3'b000:     // C.SLLI / HINT -> slli rd, rd, shamt  (RV32 shamt[5] = 1 reserved)
                    begin
                        if (IS_RV64 || !Shamt[5])
                        begin
                            Expanded = {6'b000000, Shamt, RdRs1, 3'b001, RdRs1, 7'h13};
                        end
                    end
                    3'b010:     // C.LWSP -> lw rd, uimm(x2)  (rd = 0 reserved)
                    begin
                        if (RdRs1 != 5'd0)
                        begin
                            Expanded = {UimmLwsp, 5'd2, 3'b010, RdRs1, 7'h03};
                        end
                    end
                    3'b011:
                    begin
                        if (IS_RV64)    // C.LDSP -> ld rd, uimm(x2)  (rd = 0 reserved)
                        begin
                            if (RdRs1 != 5'd0)
                            begin
                                Expanded = {UimmLdsp, 5'd2, 3'b011, RdRs1, 7'h03};
                            end
                        end
                        else            // C.FLWSP -> flw rd, uimm(x2)
                        begin
                            Expanded = {UimmLwsp, 5'd2, 3'b010, RdRs1, 7'h07};
                        end
                    end
                    3'b100:
                    begin
                        if (!Bit12)
                        begin
                            if (Rs2 == 5'd0)    // C.JR -> jalr x0, 0(rs1)  (rs1 = 0 reserved)
                            begin
                                if (RdRs1 != 5'd0)
                                begin
                                    Expanded = {12'h000, RdRs1, 3'b000, 5'd0, 7'h67};
                                end
                            end
                            else                // C.MV / HINT (rd = 0) -> add rd, x0, rs2
                            begin
                                Expanded = {7'b0000000, Rs2, 5'd0, 3'b000, RdRs1, 7'h33};
                            end
                        end
                        else
                        begin
                            if (Rs2 != 5'd0)    // C.ADD / HINT (rd = 0) -> add rd, rd, rs2
                            begin
                                Expanded = {7'b0000000, Rs2, RdRs1, 3'b000, RdRs1, 7'h33};
                            end
                            else if (RdRs1 == 5'd0) // C.EBREAK -> ebreak
                            begin
                                Expanded = 32'h0010_0073;
                            end
                            else                // C.JALR -> jalr x1, 0(rs1)
                            begin
                                Expanded = {12'h000, RdRs1, 3'b000, 5'd1, 7'h67};
                            end
                        end
                    end
                    3'b110:     // C.SWSP -> sw rs2, uimm(x2)
                    begin
                        Expanded = {UimmSwsp[11:5], Rs2, 5'd2, 3'b010, UimmSwsp[4:0], 7'h23};
                    end
                    3'b111:
                    begin
                        if (IS_RV64)    // C.SDSP -> sd rs2, uimm(x2)
                        begin
                            Expanded = {UimmSdsp[11:5], Rs2, 5'd2, 3'b011, UimmSdsp[4:0], 7'h23};
                        end
                        else            // C.FSWSP -> fsw rs2, uimm(x2)
                        begin
                            Expanded = {UimmSwsp[11:5], Rs2, 5'd2, 3'b010, UimmSwsp[4:0], 7'h27};
                        end
                    end
                    default:    // 001 C.FLDSP, 101 C.FSDSP: illegal
                    begin
                        Expanded = 32'h0000_0000;
                    end
                endcase
            end

            // ── Quadrant 3: not a compressed parcel ──────────────────────────
            default:
            begin
                Expanded = 32'h0000_0000;
            end
        endcase
    end

endmodule

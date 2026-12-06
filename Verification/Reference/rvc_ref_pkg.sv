// =============================================================================
// rvc_ref_pkg.sv
// -----------------------------------------------------------------------------
// Reference expansion of a 16-bit RVC parcel to its 32-bit base instruction,
// written from the RVC Instruction Set Listings (Unpriv §27.8, Figures 3-5,
// Table 39 HINTs) and the Zca/Zcf text (§28). Each expansion is built with
// per-format encoder functions. rvc_expand returns 32'h0 for every reserved,
// custom or illegal encoding. XLEN 32 or 64, F present, D absent.
// =============================================================================
package rvc_ref_pkg;

    // One id per RVC listing row (Figures 3-5) and per reserved/HINT variant
    typedef enum int
    {
        R_ILLEGAL0,       // Fig 3: all-zero parcel, defined illegal
        R_ADDI4SPN,       // Fig 3: C.ADDI4SPN
        R_ADDI4SPN_RES,   // Fig 3: C.ADDI4SPN (RES, uimm=0)
        R_FLD,            // Fig 3: C.FLD (no D: illegal)
        R_LW,             // Fig 3: C.LW
        R_FLW,            // Fig 3: C.FLW (RV32)
        R_LD,             // Fig 3: C.LD (RV64)
        R_Q0_RES,         // Fig 3: funct3=100 Reserved
        R_FSD,            // Fig 3: C.FSD (no D: illegal)
        R_SW,             // Fig 3: C.SW
        R_FSW,            // Fig 3: C.FSW (RV32)
        R_SD,             // Fig 3: C.SD (RV64)
        R_NOP,            // Fig 4: C.NOP (imm=0)
        R_NOP_HINT,       // Fig 4/Tbl 39: C.NOP (HINT, imm!=0)
        R_ADDI,           // Fig 4: C.ADDI
        R_ADDI_HINT,      // Fig 4/Tbl 39: C.ADDI (HINT, imm=0)
        R_JAL,            // Fig 4: C.JAL (RV32)
        R_ADDIW,          // Fig 4: C.ADDIW (RV64)
        R_ADDIW_RES,      // Fig 4: C.ADDIW (RV64; RES, rd=0)
        R_LI,             // Fig 4: C.LI
        R_LI_HINT,        // Fig 4/Tbl 39: C.LI (HINT, rd=0)
        R_ADDI16SP,       // Fig 4: C.ADDI16SP
        R_ADDI16SP_RES,   // Fig 4: C.ADDI16SP (RES, imm=0)
        R_LUI,            // Fig 4: C.LUI
        R_LUI_RES,        // Fig 4: C.LUI (RES, imm=0)
        R_LUI_HINT,       // Fig 4/Tbl 39: C.LUI (HINT, rd=0, imm!=0)
        R_SRLI,           // Fig 4: C.SRLI
        R_SRLI_HINT,      // Fig 4/Tbl 39: C.SRLI (HINT, uimm=0) = C.SRLI64
        R_SRAI,           // Fig 4: C.SRAI
        R_SRAI_HINT,      // Fig 4/Tbl 39: C.SRAI (HINT, uimm=0) = C.SRAI64
        R_ANDI,           // Fig 4: C.ANDI
        R_SUB,            // Fig 4: C.SUB
        R_XOR,            // Fig 4: C.XOR
        R_OR,             // Fig 4: C.OR
        R_AND,            // Fig 4: C.AND
        R_SUBW,           // Fig 4: C.SUBW (RV64)
        R_ADDW,           // Fig 4: C.ADDW (RV64)
        R_SUBW_ADDW_RES,  // Fig 4: C.SUBW/C.ADDW (RV32 RES)
        R_Q1_RES,         // Fig 4: the two "Reserved" rows (bit12=1, 11, funct2=10/11)
        R_J,              // Fig 4: C.J
        R_BEQZ,           // Fig 4: C.BEQZ
        R_BNEZ,           // Fig 4: C.BNEZ
        R_SHAMT5_CUSTOM,  // §27.6/Tbl 39: RV32 C.SLLI/SRLI/SRAI shamt[5]=1 (custom)
        R_SLLI,           // Fig 5: C.SLLI
        R_SLLI_HINT,      // Fig 5/Tbl 39: C.SLLI (HINT, rd=0 or imm=0)
        R_FLDSP,          // Fig 5: C.FLDSP (no D: illegal)
        R_LWSP,           // Fig 5: C.LWSP
        R_LWSP_RES,       // Fig 5: C.LWSP (RES, rd=0)
        R_FLWSP,          // Fig 5: C.FLWSP (RV32)
        R_LDSP,           // Fig 5: C.LDSP (RV64)
        R_LDSP_RES,       // Fig 5: C.LDSP (RV64; RES, rd=0)
        R_JR,             // Fig 5: C.JR
        R_JR_RES,         // Fig 5: C.JR (RES, rs1=0)
        R_MV,             // Fig 5: C.MV
        R_MV_HINT,        // Fig 5/Tbl 39: C.MV (HINT, rd=0)
        R_EBREAK,         // Fig 5: C.EBREAK
        R_JALR,           // Fig 5: C.JALR
        R_ADD,            // Fig 5: C.ADD
        R_ADD_HINT,       // Fig 5/Tbl 39: C.ADD (HINT, rd=0) incl. C.NTL.*
        R_FSDSP,          // Fig 5: C.FSDSP (no D: illegal)
        R_SWSP,           // Fig 5: C.SWSP
        R_FSWSP,          // Fig 5: C.FSWSP (RV32)
        R_SDSP,           // Fig 5: C.SDSP (RV64)
        R_COUNT
    } rvc_row_e;

    // Rows that exist only for one XLEN (Figures 3-5 "(RV32)" / "(RV64)" tags)
    function automatic bit rvc_row_applies(rvc_row_e row, int xlen);
        case (row)
            R_FLW, R_JAL, R_FSW, R_FLWSP, R_FSWSP, R_SUBW_ADDW_RES, R_SHAMT5_CUSTOM:
                return xlen == 32;
            R_LD, R_SD, R_ADDIW, R_ADDIW_RES, R_SUBW, R_ADDW, R_LDSP, R_LDSP_RES, R_SDSP:
                return xlen == 64;
            default:
                return 1'b1;
        endcase
    endfunction

    // ---- 32-bit base-format encoders (Unpriv §2.2/§2.3, Figure 1) -----------
    function automatic logic [31:0] enc_r(logic [6:0] f7, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [4:0] rd, logic [6:0] op);
        return {f7, rs2, rs1, f3, rd, op};
    endfunction

    function automatic logic [31:0] enc_i(logic [11:0] imm, logic [4:0] rs1,
                                          logic [2:0] f3, logic [4:0] rd, logic [6:0] op);
        return {imm, rs1, f3, rd, op};
    endfunction

    function automatic logic [31:0] enc_s(logic [11:0] imm, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [6:0] op);
        return {imm[11:5], rs2, rs1, f3, imm[4:0], op};
    endfunction

    function automatic logic [31:0] enc_b(logic [12:0] imm, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [6:0] op);
        return {imm[12], imm[10:5], rs2, rs1, f3, imm[4:1], imm[11], op};
    endfunction

    function automatic logic [31:0] enc_u(logic [19:0] imm, logic [4:0] rd, logic [6:0] op);
        return {imm, rd, op};
    endfunction

    function automatic logic [31:0] enc_j(logic [20:0] imm, logic [4:0] rd, logic [6:0] op);
        return {imm[20], imm[10:1], imm[11], imm[19:12], rd, op};
    endfunction

    // Base opcodes
    localparam logic [6:0] OP_LOAD    = 7'b0000011;
    localparam logic [6:0] OP_LOAD_FP = 7'b0000111;
    localparam logic [6:0] OP_IMM     = 7'b0010011;
    localparam logic [6:0] OP_IMM32   = 7'b0011011;
    localparam logic [6:0] OP_STORE   = 7'b0100011;
    localparam logic [6:0] OP_STOREFP = 7'b0100111;
    localparam logic [6:0] OP_REG     = 7'b0110011;
    localparam logic [6:0] OP_LUI     = 7'b0110111;
    localparam logic [6:0] OP_REG32   = 7'b0111011;
    localparam logic [6:0] OP_BRANCH  = 7'b1100011;
    localparam logic [6:0] OP_JALR    = 7'b1100111;
    localparam logic [6:0] OP_JAL     = 7'b1101111;
    localparam logic [31:0] EBREAK    = 32'h0010_0073;

    // Expansion plus the listing row that matched (row is always assigned)
    function automatic logic [31:0] rvc_expand_row(logic [15:0] p, int xlen, output rvc_row_e row);
        logic [2:0]  funct3;
        logic [4:0]  rdrs1;
        logic [4:0]  rs2;
        logic [4:0]  rdp;
        logic [4:0]  rs1p;
        logic [4:0]  rs2p;
        logic [5:0]  imm6;
        logic [5:0]  uimm6;
        logic [11:0] simm;
        logic [11:0] off;
        logic [11:0] sext;
        logic [20:0] jimm;
        logic [12:0] bimm;
        logic [19:0] luimm;
        bit          rv64;

        rv64   = (xlen == 64);
        funct3 = p[15:13];
        rdrs1  = p[11:7];
        rs2    = p[6:2];
        rdp    = {2'b01, p[4:2]};
        rs1p   = {2'b01, p[9:7]};
        rs2p   = {2'b01, p[4:2]};
        imm6   = {p[12], p[6:2]};
        uimm6  = {p[12], p[6:2]};
        sext   = {{6{p[12]}}, p[12], p[6:2]};
        row    = R_ILLEGAL0;

        case (p[1:0])
        2'b00:                                                           // Quadrant 0, Fig 3
        begin
            case (funct3)
            3'b000:
            begin
                // C.ADDI4SPN nzuimm[5:4|9:6|2|3]
                off = {2'b0, p[10:7], p[12:11], p[5], p[6], 2'b00};
                if (p == 16'h0000)
                begin
                    row = R_ILLEGAL0;
                    return 32'h0;
                end
                if (p[12:5] == 8'h00)
                begin
                    row = R_ADDI4SPN_RES;
                    return 32'h0;
                end
                row = R_ADDI4SPN;
                return enc_i(off, 5'd2, 3'b000, rdp, OP_IMM);
            end
            3'b001:
            begin
                row = R_FLD;                                             // Zcd needs D
                return 32'h0;
            end
            3'b010:
            begin
                // C.LW uimm[5:3] | uimm[2|6]
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};
                row = R_LW;
                return enc_i(off, rs1p, 3'b010, rdp, OP_LOAD);
            end
            3'b011:
            begin
                if (rv64)
                begin
                    // C.LD uimm[5:3] | uimm[7:6]
                    off = {4'b0, p[6:5], p[12:10], 3'b000};
                    row = R_LD;
                    return enc_i(off, rs1p, 3'b011, rdp, OP_LOAD);
                end
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};               // C.FLW (Zcf)
                row = R_FLW;
                return enc_i(off, rs1p, 3'b010, rdp, OP_LOAD_FP);
            end
            3'b100:
            begin
                row = R_Q0_RES;
                return 32'h0;
            end
            3'b101:
            begin
                row = R_FSD;                                             // Zcd needs D
                return 32'h0;
            end
            3'b110:
            begin
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};               // C.SW
                row = R_SW;
                return enc_s(off, rs2p, rs1p, 3'b010, OP_STORE);
            end
            default:
            begin
                if (rv64)
                begin
                    off = {4'b0, p[6:5], p[12:10], 3'b000};              // C.SD
                    row = R_SD;
                    return enc_s(off, rs2p, rs1p, 3'b011, OP_STORE);
                end
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};               // C.FSW (Zcf)
                row = R_FSW;
                return enc_s(off, rs2p, rs1p, 3'b010, OP_STOREFP);
            end
            endcase
        end

        2'b01:                                                           // Quadrant 1, Fig 4
        begin
            case (funct3)
            3'b000:
            begin
                // C.NOP / C.ADDI (HINT forms keep the same expansion)
                if (rdrs1 == 5'd0)
                    row = (imm6 == 6'd0) ? R_NOP : R_NOP_HINT;
                else if (imm6 == 6'd0)
                    row = R_ADDI_HINT;
                else
                    row = R_ADDI;
                return enc_i(sext, rdrs1, 3'b000, rdrs1, OP_IMM);
            end
            3'b001:
            begin
                if (!rv64)
                begin
                    // C.JAL imm[11|4|9:8|10|6|7|3:1|5]
                    jimm = {{9{p[12]}}, p[12], p[8], p[10:9], p[6], p[7], p[2], p[11], p[5:3], 1'b0};
                    row = R_JAL;
                    return enc_j(jimm, 5'd1, OP_JAL);
                end
                if (rdrs1 == 5'd0)                                       // C.ADDIW (RES, rd=0)
                begin
                    row = R_ADDIW_RES;
                    return 32'h0;
                end
                row = R_ADDIW;
                return enc_i(sext, rdrs1, 3'b000, rdrs1, OP_IMM32);
            end
            3'b010:
            begin
                row = (rdrs1 == 5'd0) ? R_LI_HINT : R_LI;                // C.LI (HINT, rd=0)
                return enc_i(sext, 5'd0, 3'b000, rdrs1, OP_IMM);
            end
            3'b011:
            begin
                if (rdrs1 == 5'd2)
                begin
                    // C.ADDI16SP nzimm[9|4|6|8:7|5]
                    simm = {{3{p[12]}}, p[4:3], p[5], p[2], p[6], 4'b0000};
                    if (imm6 == 6'd0)
                    begin
                        row = R_ADDI16SP_RES;
                        return 32'h0;
                    end
                    row = R_ADDI16SP;
                    return enc_i(simm, 5'd2, 3'b000, 5'd2, OP_IMM);
                end
                // C.LUI nzimm[17|16:12]
                luimm = {{14{p[12]}}, p[12], p[6:2]};
                if (imm6 == 6'd0)
                begin
                    row = R_LUI_RES;
                    return 32'h0;
                end
                row = (rdrs1 == 5'd0) ? R_LUI_HINT : R_LUI;
                return enc_u(luimm, rdrs1, OP_LUI);
            end
            3'b100:
            begin
                case (p[11:10])
                2'b00,
                2'b01:
                begin
                    // C.SRLI / C.SRAI shamt (shamt[5] must be 0 on RV32, §27.6)
                    if (!rv64 && uimm6[5])
                    begin
                        row = R_SHAMT5_CUSTOM;
                        return 32'h0;
                    end
                    if (p[11:10] == 2'b00)
                    begin
                        row = (uimm6 == 6'd0) ? R_SRLI_HINT : R_SRLI;
                        return enc_i({6'b000000, uimm6}, rs1p, 3'b101, rs1p, OP_IMM);
                    end
                    row = (uimm6 == 6'd0) ? R_SRAI_HINT : R_SRAI;
                    return enc_i({6'b010000, uimm6}, rs1p, 3'b101, rs1p, OP_IMM);
                end
                2'b10:
                begin
                    row = R_ANDI;
                    return enc_i(sext, rs1p, 3'b111, rs1p, OP_IMM);
                end
                default:
                begin
                    if (!p[12])
                    begin
                        case (p[6:5])
                        2'b00:
                        begin
                            row = R_SUB;
                            return enc_r(7'b0100000, rs2p, rs1p, 3'b000, rs1p, OP_REG);
                        end
                        2'b01:
                        begin
                            row = R_XOR;
                            return enc_r(7'b0000000, rs2p, rs1p, 3'b100, rs1p, OP_REG);
                        end
                        2'b10:
                        begin
                            row = R_OR;
                            return enc_r(7'b0000000, rs2p, rs1p, 3'b110, rs1p, OP_REG);
                        end
                        default:
                        begin
                            row = R_AND;
                            return enc_r(7'b0000000, rs2p, rs1p, 3'b111, rs1p, OP_REG);
                        end
                        endcase
                    end
                    if (p[6])                                            // the two Reserved rows
                    begin
                        row = R_Q1_RES;
                        return 32'h0;
                    end
                    if (!rv64)                                           // RV32 RES
                    begin
                        row = R_SUBW_ADDW_RES;
                        return 32'h0;
                    end
                    if (!p[5])
                    begin
                        row = R_SUBW;
                        return enc_r(7'b0100000, rs2p, rs1p, 3'b000, rs1p, OP_REG32);
                    end
                    row = R_ADDW;
                    return enc_r(7'b0000000, rs2p, rs1p, 3'b000, rs1p, OP_REG32);
                end
                endcase
            end
            3'b101:
            begin
                // C.J imm[11|4|9:8|10|6|7|3:1|5]
                jimm = {{9{p[12]}}, p[12], p[8], p[10:9], p[6], p[7], p[2], p[11], p[5:3], 1'b0};
                row = R_J;
                return enc_j(jimm, 5'd0, OP_JAL);
            end
            default:
            begin
                // C.BEQZ / C.BNEZ imm[8|4:3] | imm[7:6|2:1|5]
                bimm = {{4{p[12]}}, p[12], p[6:5], p[2], p[11:10], p[4:3], 1'b0};
                if (!funct3[0])
                begin
                    row = R_BEQZ;
                    return enc_b(bimm, 5'd0, rs1p, 3'b000, OP_BRANCH);
                end
                row = R_BNEZ;
                return enc_b(bimm, 5'd0, rs1p, 3'b001, OP_BRANCH);
            end
            endcase
        end

        default:                                                         // Quadrant 2, Fig 5
        begin
            case (funct3)
            3'b000:
            begin
                // C.SLLI shamt (shamt[5] must be 0 on RV32, §27.6)
                if (!rv64 && uimm6[5])
                begin
                    row = R_SHAMT5_CUSTOM;
                    return 32'h0;
                end
                row = (rdrs1 == 5'd0 || uimm6 == 6'd0) ? R_SLLI_HINT : R_SLLI;
                return enc_i({6'b000000, uimm6}, rdrs1, 3'b001, rdrs1, OP_IMM);
            end
            3'b001:
            begin
                row = R_FLDSP;                                           // Zcd needs D
                return 32'h0;
            end
            3'b010:
            begin
                // C.LWSP uimm[5] | uimm[4:2|7:6]
                off = {4'b0, p[3:2], p[12], p[6:4], 2'b00};
                if (rdrs1 == 5'd0)
                begin
                    row = R_LWSP_RES;
                    return 32'h0;
                end
                row = R_LWSP;
                return enc_i(off, 5'd2, 3'b010, rdrs1, OP_LOAD);
            end
            3'b011:
            begin
                if (rv64)
                begin
                    // C.LDSP uimm[5] | uimm[4:3|8:6]
                    off = {3'b0, p[4:2], p[12], p[6:5], 3'b000};
                    if (rdrs1 == 5'd0)
                    begin
                        row = R_LDSP_RES;
                        return 32'h0;
                    end
                    row = R_LDSP;
                    return enc_i(off, 5'd2, 3'b011, rdrs1, OP_LOAD);
                end
                off = {4'b0, p[3:2], p[12], p[6:4], 2'b00};              // C.FLWSP (Zcf)
                row = R_FLWSP;
                return enc_i(off, 5'd2, 3'b010, rdrs1, OP_LOAD_FP);
            end
            3'b100:
            begin
                if (!p[12])
                begin
                    if (rs2 == 5'd0)
                    begin
                        if (rdrs1 == 5'd0)
                        begin
                            row = R_JR_RES;
                            return 32'h0;
                        end
                        row = R_JR;
                        return enc_i(12'h000, rdrs1, 3'b000, 5'd0, OP_JALR);
                    end
                    row = (rdrs1 == 5'd0) ? R_MV_HINT : R_MV;
                    return enc_r(7'b0000000, rs2, 5'd0, 3'b000, rdrs1, OP_REG);
                end
                if (rs2 == 5'd0)
                begin
                    if (rdrs1 == 5'd0)
                    begin
                        row = R_EBREAK;
                        return EBREAK;
                    end
                    row = R_JALR;
                    return enc_i(12'h000, rdrs1, 3'b000, 5'd1, OP_JALR);
                end
                row = (rdrs1 == 5'd0) ? R_ADD_HINT : R_ADD;
                return enc_r(7'b0000000, rs2, rdrs1, 3'b000, rdrs1, OP_REG);
            end
            3'b101:
            begin
                row = R_FSDSP;                                           // Zcd needs D
                return 32'h0;
            end
            3'b110:
            begin
                off = {4'b0, p[8:7], p[12:9], 2'b00};                    // C.SWSP uimm[5:2|7:6]
                row = R_SWSP;
                return enc_s(off, rs2, 5'd2, 3'b010, OP_STORE);
            end
            default:
            begin
                if (rv64)
                begin
                    off = {3'b0, p[9:7], p[12:10], 3'b000};              // C.SDSP uimm[5:3|8:6]
                    row = R_SDSP;
                    return enc_s(off, rs2, 5'd2, 3'b011, OP_STORE);
                end
                off = {4'b0, p[8:7], p[12:9], 2'b00};                    // C.FSWSP (Zcf)
                row = R_FSWSP;
                return enc_s(off, rs2, 5'd2, 3'b010, OP_STOREFP);
            end
            endcase
        end
        endcase
    endfunction

    function automatic logic [31:0] rvc_expand(logic [15:0] p, int xlen);
        rvc_row_e row;
        return rvc_expand_row(p, xlen, row);
    endfunction

endpackage

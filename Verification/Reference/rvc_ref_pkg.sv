// Used by riscv_iss_pkg, rvc_top and fetch_predictor_pkg via import.
package rvc_ref_pkg;

    typedef enum int
    {
        R_ILLEGAL0,
        R_ADDI4SPN,
        R_ADDI4SPN_RES,
        R_FLD,
        R_LW,
        R_FLW,
        R_LD,
        R_Q0_RES,
        R_FSD,
        R_SW,
        R_FSW,
        R_SD,
        R_NOP,
        R_NOP_HINT,
        R_ADDI,
        R_ADDI_HINT,
        R_JAL,
        R_ADDIW,
        R_ADDIW_RES,
        R_LI,
        R_LI_HINT,
        R_ADDI16SP,
        R_ADDI16SP_RES,
        R_LUI,
        R_LUI_RES,
        R_LUI_HINT,
        R_SRLI,
        R_SRLI_HINT,
        R_SRAI,
        R_SRAI_HINT,
        R_ANDI,
        R_SUB,
        R_XOR,
        R_OR,
        R_AND,
        R_SUBW,
        R_ADDW,
        R_SUBW_ADDW_RES,
        R_Q1_RES,
        R_J,
        R_BEQZ,
        R_BNEZ,
        R_SHAMT5_CUSTOM,
        R_SLLI,
        R_SLLI_HINT,
        R_FLDSP,
        R_LWSP,
        R_LWSP_RES,
        R_FLWSP,
        R_LDSP,
        R_LDSP_RES,
        R_JR,
        R_JR_RES,
        R_MV,
        R_MV_HINT,
        R_EBREAK,
        R_JALR,
        R_ADD,
        R_ADD_HINT,
        R_FSDSP,
        R_SWSP,
        R_FSWSP,
        R_SDSP,
        R_COUNT
    } rvc_row_e;

    // Tells whether a listing row exists at the given XLEN.
    function automatic bit rvc_row_applies(rvc_row_e row, int xlen);
        // Selects the XLEN that a listing row requires.
        case (row)
            R_FLW, R_JAL, R_FSW, R_FLWSP, R_FSWSP, R_SUBW_ADDW_RES, R_SHAMT5_CUSTOM:
                return xlen == 32;
            R_LD, R_SD, R_ADDIW, R_ADDIW_RES, R_SUBW, R_ADDW, R_LDSP, R_LDSP_RES, R_SDSP:
                return xlen == 64;
            default:
                return 1'b1;
        endcase
    endfunction

    // Encodes an R-type 32-bit instruction word.
    function automatic logic [31:0] enc_r(logic [6:0] f7, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [4:0] rd, logic [6:0] op);
        return {f7, rs2, rs1, f3, rd, op};
    endfunction

    // Encodes an I-type 32-bit instruction word.
    function automatic logic [31:0] enc_i(logic [11:0] imm, logic [4:0] rs1,
                                          logic [2:0] f3, logic [4:0] rd, logic [6:0] op);
        return {imm, rs1, f3, rd, op};
    endfunction

    // Encodes an S-type 32-bit instruction word.
    function automatic logic [31:0] enc_s(logic [11:0] imm, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [6:0] op);
        return {imm[11:5], rs2, rs1, f3, imm[4:0], op};
    endfunction

    // Encodes a B-type 32-bit instruction word.
    function automatic logic [31:0] enc_b(logic [12:0] imm, logic [4:0] rs2, logic [4:0] rs1,
                                          logic [2:0] f3, logic [6:0] op);
        return {imm[12], imm[10:5], rs2, rs1, f3, imm[4:1], imm[11], op};
    endfunction

    // Encodes a U-type 32-bit instruction word.
    function automatic logic [31:0] enc_u(logic [19:0] imm, logic [4:0] rd, logic [6:0] op);
        return {imm, rd, op};
    endfunction

    // Encodes a J-type 32-bit instruction word.
    function automatic logic [31:0] enc_j(logic [20:0] imm, logic [4:0] rd, logic [6:0] op);
        return {imm[20], imm[10:1], imm[11], imm[19:12], rd, op};
    endfunction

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

    // Expands a compressed parcel to its 32-bit form and reports the listing row that matched.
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

        // Selects the quadrant from the two low bits of the parcel.
        case (p[1:0])
        2'b00:
        begin
            // Selects the quadrant 0 operation by funct3.
            case (funct3)
            3'b000:
            begin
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
                row = R_FLD;
                off = '0;
                off[7:6] = p[6:5];
                off[5:3] = p[12:10];
                return enc_i(off, rs1p, 3'b011, rdp, OP_LOAD_FP);
            end
            3'b010:
            begin
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};
                row = R_LW;
                return enc_i(off, rs1p, 3'b010, rdp, OP_LOAD);
            end
            3'b011:
            begin
                if (rv64)
                begin
                    off = {4'b0, p[6:5], p[12:10], 3'b000};
                    row = R_LD;
                    return enc_i(off, rs1p, 3'b011, rdp, OP_LOAD);
                end
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};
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
                row = R_FSD;
                off = '0;
                off[7:6] = p[6:5];
                off[5:3] = p[12:10];
                return enc_s(off, rs2p, rs1p, 3'b011, OP_STOREFP);
            end
            3'b110:
            begin
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};
                row = R_SW;
                return enc_s(off, rs2p, rs1p, 3'b010, OP_STORE);
            end
            default:
            begin
                if (rv64)
                begin
                    off = {4'b0, p[6:5], p[12:10], 3'b000};
                    row = R_SD;
                    return enc_s(off, rs2p, rs1p, 3'b011, OP_STORE);
                end
                off = {5'b0, p[5], p[12:10], p[6], 2'b00};
                row = R_FSW;
                return enc_s(off, rs2p, rs1p, 3'b010, OP_STOREFP);
            end
            endcase
        end

        2'b01:
        begin
            // Selects the quadrant 1 operation by funct3.
            case (funct3)
            3'b000:
            begin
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
                    jimm = {{9{p[12]}}, p[12], p[8], p[10:9], p[6], p[7], p[2], p[11], p[5:3], 1'b0};
                    row = R_JAL;
                    return enc_j(jimm, 5'd1, OP_JAL);
                end
                if (rdrs1 == 5'd0)
                begin
                    row = R_ADDIW_RES;
                    return 32'h0;
                end
                row = R_ADDIW;
                return enc_i(sext, rdrs1, 3'b000, rdrs1, OP_IMM32);
            end
            3'b010:
            begin
                row = (rdrs1 == 5'd0) ? R_LI_HINT : R_LI;
                return enc_i(sext, 5'd0, 3'b000, rdrs1, OP_IMM);
            end
            3'b011:
            begin
                if (rdrs1 == 5'd2)
                begin
                    simm = {{3{p[12]}}, p[4:3], p[5], p[2], p[6], 4'b0000};
                    if (imm6 == 6'd0)
                    begin
                        row = R_ADDI16SP_RES;
                        return 32'h0;
                    end
                    row = R_ADDI16SP;
                    return enc_i(simm, 5'd2, 3'b000, 5'd2, OP_IMM);
                end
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
                // Selects the quadrant 1 arithmetic group by bits 11:10.
                case (p[11:10])
                2'b00,
                2'b01:
                begin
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
                        // Selects the register-register operation by bits 6:5.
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
                    if (p[6])
                    begin
                        row = R_Q1_RES;
                        return 32'h0;
                    end
                    if (!rv64)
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
                jimm = {{9{p[12]}}, p[12], p[8], p[10:9], p[6], p[7], p[2], p[11], p[5:3], 1'b0};
                row = R_J;
                return enc_j(jimm, 5'd0, OP_JAL);
            end
            default:
            begin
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

        default:
        begin
            // Selects the quadrant 2 operation by funct3.
            case (funct3)
            3'b000:
            begin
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
                row = R_FLDSP;
                off = '0;
                off[8:6] = p[4:2];
                off[5] = p[12];
                off[4:3] = p[6:5];
                return enc_i(off, 5'd2, 3'b011, rdrs1, OP_LOAD_FP);
            end
            3'b010:
            begin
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
                    off = {3'b0, p[4:2], p[12], p[6:5], 3'b000};
                    if (rdrs1 == 5'd0)
                    begin
                        row = R_LDSP_RES;
                        return 32'h0;
                    end
                    row = R_LDSP;
                    return enc_i(off, 5'd2, 3'b011, rdrs1, OP_LOAD);
                end
                off = {4'b0, p[3:2], p[12], p[6:4], 2'b00};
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
                row = R_FSDSP;
                off = '0;
                off[8:6] = p[9:7];
                off[5:3] = p[12:10];
                return enc_s(off, rs2, 5'd2, 3'b011, OP_STOREFP);
            end
            3'b110:
            begin
                off = {4'b0, p[8:7], p[12:9], 2'b00};
                row = R_SWSP;
                return enc_s(off, rs2, 5'd2, 3'b010, OP_STORE);
            end
            default:
            begin
                if (rv64)
                begin
                    off = {3'b0, p[9:7], p[12:10], 3'b000};
                    row = R_SDSP;
                    return enc_s(off, rs2, 5'd2, 3'b011, OP_STORE);
                end
                off = {4'b0, p[8:7], p[12:9], 2'b00};
                row = R_FSWSP;
                return enc_s(off, rs2, 5'd2, 3'b010, OP_STOREFP);
            end
            endcase
        end
        endcase
    endfunction

    // Expands a compressed parcel to its 32-bit form.
    function automatic logic [31:0] rvc_expand(logic [15:0] p, int xlen);
        rvc_row_e row;
        return rvc_expand_row(p, xlen, row);
    endfunction

endpackage

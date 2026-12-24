// Used by decode_env_pkg.
package decode_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import decode_item_pkg::*;
    import decode_reg_block_pkg::*;

    // Used by decode_env_pkg.
    class decode_predictor extends base_predictor #(decode_item);

        `uvm_component_utils(decode_predictor)

        localparam bit IS_RV64 = (FINAL_DATA_WIDTH == 64);
        localparam int XL = FINAL_DATA_WIDTH;

        // Constructs the decode_predictor component with its name and parent.
        function new (string name = "decode_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        decode_item q, exp_clone;
        decode_item shadow_input;

        decode_reg_block decode_regs;

        // Creates the expected-item buffer and fetches the register block from the config database.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            q = decode_item::type_id::create("q");
            if(!uvm_config_db #(decode_reg_block)::get(this,"","REG_BLOCK",decode_regs))
                `uvm_fatal(get_type_name(), "predictor couldn't receive decode_regs")
            decode_regs.reset();
            bubble(q);
        endfunction:build_phase

        // Resets the register model and clears the expected-item pipeline on reset.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            decode_regs.reset();
            bubble(q);
        endtask:reset_phase

        // ID/EX after reset or a flush: an invalid instruction with no side effect
        function void bubble(decode_item e);
            e.ValidE = 0;
            e.FetchExcE = 0;
            e.FetchExcCauseE = InstrAccessFault;
            e.IsCompressedE = 0;
            e.FetchExcHiE = 0;
            e.Rs1E = zero;
            e.Rs2E = zero;
            e.RdE = zero;
            e.RD1E = '0;
            e.RD2E = '0;
            e.SignImmE = '0;
            e.PCBranchE = '0;
            e.PCPlus4E = '0;
            e.funct3E = '0;
            e.ALUControlE = ADD;
            e.RegWriteE = 0;
            e.SelectorE = ALUToReg;
            e.MemWriteE = 0;
            e.MemReadE = 0;
            e.BranchE = 0;
            e.JumpE = 0;
            e.JalrE = 0;
            e.ALUSrcE = 0;
            e.AuipcE = 0;
            e.WordOpE = 0;
            e.CsrAccessE = 0;
            e.AmoE = 0;
            e.AmoOpE = AMO_ADD;
            e.CsrOperationE = csrrw;
            e.CsrIndexE = mstatus;
            e.EcallE = 0;
            e.EbreakE = 0;
            e.MRetE = 0;
            e.SRetE = 0;
            e.WfiE = 0;
            e.SFenceVmaE = 0;
            e.IllegaleInstructionE = 0;
            e.RdFE = f0;
            e.Rs1FE = f0;
            e.Rs2FE = f0;
            e.RD1FE = '0;
            e.RD2FE = '0;
            e.FPUControlE = NOOPERATION;
            e.FmtE = SINGLE;
            e.RoundModeE = RNE;
            e.FPURegWriteE = 0;
            e.MoveOperationE = FPUToFPU;
            e.FPUValidE = 0;
            e.Rs3FE = f0;
            e.RD3FE = '0;
            e.FpLoadE = 0;
            e.FpStoreE = 0;
            e.chk_all = 1;
            e.chk_rs1 = 0;
            e.chk_rs2 = 0;
            e.chk_imm = 0;
            e.chk_tgt = 0;
            e.chk_alu = 0;
            e.chk_fp = 0;
            e.chk_fp3 = 0;
            e.chk_csr = 0;
        endfunction:bubble

        // Sign-extends the low bits of v to the full XLEN width.
        function automatic logic [XL-1:0] sext(logic [XL-1:0] v, int bits);
            logic [XL-1:0] m = XL'(1) << (bits - 1);
            v = v & ((XL'(1) << bits) - 1);
            return (v ^ m) - m;
        endfunction:sext

        // Applies a register write-back to the predicted register values.
        function void apply_wb(decode_item t);
            if(t.RegWriteW && (t.RdW != zero))
                void'(decode_regs.gpr_rf.regs[int'(t.RdW)].predict(t.ResultW, .kind(UVM_PREDICT_WRITE)));
            if(t.FPURegWriteW)
                void'(decode_regs.fpr_rf.regs[int'(t.RdFW)].predict(t.FPUOutW, .kind(UVM_PREDICT_WRITE)));
        endfunction:apply_wb

        // Returns the rs1 register index for the instruction format, or x0 when it has no rs1 field.
        function automatic gpr_t rs1_of(logic [31:0] in);
            opcode_t op = opcode_t'(in[6:0]);
            return (op inside {LUI, AUIPC, JAL, MISC_MEM}) ? zero : gpr_t'(in[19:15]);
        endfunction:rs1_of

        // Returns the rs2 register index for the instruction format, or x0 when it has no rs2 field.
        function automatic gpr_t rs2_of(logic [31:0] in);
            opcode_t op = opcode_t'(in[6:0]);
            return (op inside {R_TYPE, OP_32, S_TYPE, B_TYPE, AMO}) ? gpr_t'(in[24:20]) : zero;
        endfunction:rs2_of

        // Decodes one instruction from the ISA tables into e.
        function void decode(decode_item t, decode_item e);
            logic [31:0] in = t.InstructionD;
            logic [6:0]  f7 = in[31:25];
            logic [2:0]  f3 = in[14:12];
            logic [4:0]  rs2f = in[24:20];
            logic [XL-1:0] pc = t.PCPlus4D - (t.IsCompressedD ? XL'(2) : XL'(4));
            logic [XL-1:0] immI, immS, immB, immU, immJ;
            bit legal, wsh;
            bit fp_insn = 0;

            immI = sext(XL'(in[31:20]), 12);
            immS = sext(XL'({in[31:25], in[11:7]}), 12);
            immB = sext(XL'({in[31], in[7], in[30:25], in[11:8], 1'b0}), 13);
            immU = sext(XL'({in[31:12], 12'b0}), 32);
            immJ = sext(XL'({in[31], in[19:12], in[20], in[30:21], 1'b0}), 21);

            bubble(e);
            e.ValidE  = t.ValidD;
            e.FetchExcE = t.FetchExcD;
            e.FetchExcCauseE = t.FetchExcCauseD;
            e.IsCompressedE = t.IsCompressedD;
            e.FetchExcHiE = t.FetchExcHiD;
            e.PCPlus4E = t.PCPlus4D;
            e.funct3E = f3;
            e.RdE     = gpr_t'(in[11:7]);
            e.Rs1E    = rs1_of(in);
            e.Rs2E    = rs2_of(in);
            e.RD1E    = signed'(decode_regs.gpr_rf.regs[int'(e.Rs1E)].get_mirrored_value());
            e.RD2E    = signed'(decode_regs.gpr_rf.regs[int'(e.Rs2E)].get_mirrored_value());
            e.Rs1FE   = fpr_t'(in[19:15]);
            e.Rs2FE   = fpr_t'(rs2f);
            e.RdFE    = fpr_t'(in[11:7]);
            e.RD1FE   = decode_regs.fpr_rf.regs[int'(e.Rs1FE)].get_mirrored_value();
            e.RD2FE   = decode_regs.fpr_rf.regs[int'(e.Rs2FE)].get_mirrored_value();
            e.Rs3FE   = fpr_t'(in[31:27]);
            e.RD3FE   = decode_regs.fpr_rf.regs[int'(e.Rs3FE)].get_mirrored_value();
            e.RoundModeE = round_mode_t'(f3);
            e.CsrOperationE = csr_t'(f3);
            e.CsrIndexE = csr_index_t'(in[31:20]);
            e.chk_alu = 1;
            legal = 0;

            // Decodes the instruction by major opcode into its control signals.
            case(opcode_t'(in[6:0]))
                R_TYPE, OP_32: begin
                    wsh = (opcode_t'(in[6:0]) == OP_32);
                    e.RegWriteE = 1;
                    e.WordOpE = wsh;
                    e.chk_rs1 = 1;
                    e.chk_rs2 = 1;
                    if(f7 == 7'b000_0000)
                    begin
                        legal = !wsh || (f3 inside {3'b000, 3'b001, 3'b101});
                        // Selects the ALU control for each funct3 value of the register-register operations.
                        case(f3)
                            3'b000: e.ALUControlE = ADD;
                            3'b001: e.ALUControlE = SLL;
                            3'b010: e.ALUControlE = SLT;
                            3'b011: e.ALUControlE = SLTU;
                            3'b100: e.ALUControlE = XOR;
                            3'b101: e.ALUControlE = SRL;
                            3'b110: e.ALUControlE = OR;
                            3'b111: e.ALUControlE = AND;
                        endcase
                    end
                    else if(f7 == 7'b010_0000)
                    begin
                        legal = (f3 == 3'b000) || (f3 == 3'b101);
                        e.ALUControlE = (f3 == 3'b000) ? SUB : SRA;
                    end
                    else if(f7 == 7'b000_0001)
                    begin
                        legal = !wsh || (f3 inside {3'b000, 3'b100, 3'b101, 3'b110, 3'b111});
                        // Selects the multiply and divide control for each funct3 value of the M-extension operations.
                        case(f3)
                            3'b000: e.ALUControlE = MUL;
                            3'b001: e.ALUControlE = MULH;
                            3'b010: e.ALUControlE = MULHSU;
                            3'b011: e.ALUControlE = MULHU;
                            3'b100: e.ALUControlE = DIV;
                            3'b101: e.ALUControlE = DIVU;
                            3'b110: e.ALUControlE = REM;
                            3'b111: e.ALUControlE = REMU;
                        endcase
                    end
                    if(wsh && !IS_RV64)
                        legal = 0;
                end
                I_TYPE, OP_IMM_32: begin
                    wsh = (opcode_t'(in[6:0]) == OP_IMM_32);
                    e.RegWriteE = 1;
                    e.ALUSrcE = 1;
                    e.WordOpE = wsh;
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immI;
                    // Selects the ALU control for each funct3 value of the immediate operations.
                    case(f3)
                        3'b000: begin
                                    legal = 1;
                                    e.ALUControlE = ADD;
                                end
                        3'b010: begin
                                    legal = !wsh;
                                    e.ALUControlE = SLT;
                                end
                        3'b011: begin
                                    legal = !wsh;
                                    e.ALUControlE = SLTU;
                                end
                        3'b100: begin
                                    legal = !wsh;
                                    e.ALUControlE = XOR;
                                end
                        3'b110: begin
                                    legal = !wsh;
                                    e.ALUControlE = OR;
                                end
                        3'b111: begin
                                    legal = !wsh;
                                    e.ALUControlE = AND;
                                end
                        3'b001: begin
                            e.ALUControlE = SLL;
                            legal = (IS_RV64 && !wsh) ? (in[31:26] == 6'b0) : (in[31:25] == 7'b0);
                        end
                        3'b101: begin
                            if((IS_RV64 && !wsh) ? (in[31:26] == 6'b000000) : (in[31:25] == 7'b0000000))
                            begin
                                legal = 1;
                                e.ALUControlE = SRL;
                            end
                            else if((IS_RV64 && !wsh) ? (in[31:26] == 6'b010000) : (in[31:25] == 7'b0100000))
                            begin
                                legal = 1;
                                e.ALUControlE = SRA;
                            end
                        end
                    endcase
                    if(wsh && !IS_RV64)
                        legal = 0;
                end
                LOAD: begin
                    e.RegWriteE = 1;
                    e.MemReadE = 1;
                    e.SelectorE = MemToReg;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immI;
                    legal = (f3 inside {3'b000, 3'b001, 3'b010, 3'b100, 3'b101}) ||
                            (IS_RV64 && (f3 inside {3'b011, 3'b110}));
                end
                S_TYPE: begin
                    e.MemWriteE = 1;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_rs1 = 1;
                    e.chk_rs2 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immS;
                    legal = (f3 inside {3'b000, 3'b001, 3'b010}) || (IS_RV64 && (f3 == 3'b011));
                end
                B_TYPE: begin
                    e.BranchE = 1;
                    e.chk_rs1 = 1;
                    e.chk_rs2 = 1;
                    e.chk_imm = 1;
                    e.chk_tgt = 1;
                    e.SignImmE = immB;
                    e.PCBranchE = pc + immB;
                    e.ALUControlE = (f3[2:1] == 2'b11) ? SLTU : SUB;
                    legal = !(f3 inside {3'b010, 3'b011});
                end
                JAL: begin
                    e.JumpE = 1;
                    e.RegWriteE = 1;
                    e.SelectorE = PCToReg;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_imm = 1;
                    e.chk_tgt = 1;
                    e.SignImmE = immJ;
                    e.PCBranchE = pc + immJ;
                    legal = 1;
                end
                JALR: begin
                    e.JumpE = 1;
                    e.JalrE = 1;
                    e.RegWriteE = 1;
                    e.SelectorE = PCToReg;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immI;
                    legal = (f3 == 3'b000);
                end
                LUI, AUIPC: begin
                    e.RegWriteE = 1;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.AuipcE = (opcode_t'(in[6:0]) == AUIPC);
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.chk_tgt = 1;
                    e.SignImmE = immU;
                    e.PCBranchE = pc + immU;
                    legal = 1;
                end
                AMO: begin
                    e.AmoE = 1;
                    e.AmoOpE = amo_op_t'(in[31:27]);
                    e.RegWriteE = 1;
                    e.SelectorE = MemToReg;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.MemReadE = (in[31:27] != 5'b00011);
                    e.MemWriteE = (in[31:27] != 5'b00010);
                    e.chk_rs1 = 1;
                    e.chk_rs2 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = '0;
                    legal = ((f3 == 3'b010) || (IS_RV64 && (f3 == 3'b011))) &&
                            (in[31:27] inside {5'b00000, 5'b00001, 5'b00010, 5'b00011, 5'b00100, 5'b01000,
                                               5'b01100, 5'b10000, 5'b10100, 5'b11000, 5'b11100}) &&
                            !((in[31:27] == 5'b00010) && (rs2f != 0));
                end
                MISC_MEM: begin
                    e.chk_alu = 0;
                    legal = f3 inside {3'b000, 3'b001};
                end
                CSR: begin
                    e.chk_alu = 0;
                    if(f3 == 3'b000)
                    begin
                        if(in[31:25] == 7'b0001001 && in[11:7] == '0)
                        begin
                            legal = 1;
                            e.SFenceVmaE = 1;
                        end
                        else if(in[19:7] == '0)
                            // Decodes the SYSTEM instruction selected by the 12-bit immediate field.
                            case(in[31:20])
                                12'h000: begin
                                             legal = 1;
                                             e.EcallE = 1;
                                         end
                                12'h001: begin
                                             legal = 1;
                                             e.EbreakE = 1;
                                         end
                                12'h302: begin
                                             legal = 1;
                                             e.MRetE = 1;
                                         end
                                12'h102: begin
                                             legal = 1;
                                             e.SRetE = 1;
                                         end
                                12'h105: begin
                                             legal = 1;
                                             e.WfiE = 1;
                                         end
                            endcase
                    end
                    else if(f3 != 3'b100)
                    begin
                        e.CsrAccessE = 1;
                        e.RegWriteE = 1;
                        e.SelectorE = CSRToReg;
                        e.chk_rs1 = 1;
                        e.chk_csr = 1;
                        legal = !((in[31:30] == 2'b11) && ((f3[1:0] == 2'b01) || (in[19:15] != 0)));
                    end
                end
                LOAD_FP: begin
                    fp_insn = 1;
                    e.FPURegWriteE = 1;
                    e.MemReadE = 1;
                    e.FpLoadE = 1;
                    e.SelectorE = MemToReg;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_fp = 1;
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immI;
                    legal = (f3 == 3'b010) || (f3 == 3'b011);
                end
                STORE_FP: begin
                    fp_insn = 1;
                    e.MemWriteE = 1;
                    e.FpStoreE = 1;
                    e.ALUSrcE = 1;
                    e.ALUControlE = ADD;
                    e.chk_fp = 1;
                    e.chk_rs1 = 1;
                    e.chk_imm = 1;
                    e.SignImmE = immS;
                    legal = (f3 == 3'b010) || (f3 == 3'b011);
                end
                FMADD, FMSUB, FNMSUB, FNMADD: begin
                    fp_insn = 1;
                    e.chk_alu = 0;
                    e.chk_fp = 1;
                    e.chk_fp3 = 1;
                    e.FPURegWriteE = 1;
                    // Maps each floating-point opcode to its FPU control.
                    case(opcode_t'(in[6:0]))
                        FMADD:   e.FPUControlE = FMADD_S;
                        FMSUB:   e.FPUControlE = FMSUB_S;
                        FNMSUB:  e.FPUControlE = FNMSUB_S;
                        default: e.FPUControlE = FNMADD_S;
                    endcase
                    e.FmtE = (in[26:25] == 2'b01) ? DOUBLE : SINGLE;
                    e.FPUValidE = !in[26] && !rm_reserved(f3, t.Frm);
                    legal = e.FPUValidE;
                end
                FLOATING_PT: begin
                    fp_insn = 1;
                    e.chk_alu = 0;
                    e.chk_fp = 1;
                    legal = fp_decode(in, e, t.Frm);
                    if(e.MoveOperationE == RegToFPU)
                        e.chk_rs1 = 1;
                end
                default: legal = 0;
            endcase

            if(fp_insn && t.FsOff)
                legal = 0;
            e.IllegaleInstructionE = !legal;
            if(!legal)
                e.chk_all = 0;
        endfunction:decode

        // OP-FP (single): returns 1 for a legal encoding
        function automatic bit rm_reserved(logic [2:0] rm, logic [2:0] frm);
            return (rm inside {3'b101, 3'b110}) || ((rm == 3'b111) && (frm inside {3'b101, 3'b110, 3'b111}));
        endfunction:rm_reserved

        // Decodes a floating-point instruction into its FPU control, format and register controls.
        function bit fp_decode(logic [31:0] in, decode_item e, logic [2:0] frm);
            logic [4:0] f5 = in[31:27];
            logic [1:0] fmt = in[26:25];
            logic [2:0] f3 = in[14:12];
            logic [4:0] rs2f = in[24:20];
            bit uses_rm = 0;
            bit dbl = (fmt == 2'b01);
            e.FPUControlE = NOOPERATION;
            e.FmtE = dbl ? DOUBLE : SINGLE;
            if(fmt[1])
                return 0;
            // Decodes the floating-point operation selected by the funct5 field.
            case(f5)
                5'b01000: begin
                              if((!dbl && (rs2f == 5'd1)) || (dbl && (rs2f == 5'd0)))
                              begin
                                  e.FPUControlE = dbl ? FCVT_D_S : FCVT_S_D;
                                  e.FPURegWriteE = 1;
                                  uses_rm = 1;
                              end
                          end
                5'b00000: begin
                              e.FPUControlE = FADD_S;
                              e.FPURegWriteE = 1;
                              uses_rm = 1;
                          end
                5'b00001: begin
                              e.FPUControlE = FSUB_S;
                              e.FPURegWriteE = 1;
                              uses_rm = 1;
                          end
                5'b00010: begin
                              e.FPUControlE = FMUL_S;
                              e.FPURegWriteE = 1;
                              uses_rm = 1;
                          end
                5'b00011: begin
                              e.FPUControlE = FDIV_S;
                              e.FPURegWriteE = 1;
                              uses_rm = 1;
                          end
                5'b01011: if(rs2f == 0)
                begin
                    e.FPUControlE = FSQRT_S;
                    e.FPURegWriteE = 1;
                    uses_rm = 1;
                end
                5'b00100: case(f3)
                              3'b000: begin
                                          e.FPUControlE = FSGNJ_S;
                                          e.FPURegWriteE = 1;
                                      end
                              3'b001: begin
                                          e.FPUControlE = FSGNJN_S;
                                          e.FPURegWriteE = 1;
                                      end
                              3'b010: begin
                                          e.FPUControlE = FSGNJX_S;
                                          e.FPURegWriteE = 1;
                                      end
                          endcase
                5'b00101: case(f3)
                              3'b000: begin
                                          e.FPUControlE = FMIN_S;
                                          e.FPURegWriteE = 1;
                                      end
                              3'b001: begin
                                          e.FPUControlE = FMAX_S;
                                          e.FPURegWriteE = 1;
                                      end
                          endcase
                5'b11000: if((rs2f inside {0, 1}) || (IS_RV64 && (rs2f inside {2, 3})))
                          begin
                              // Selects the floating-point to integer conversion from the rs2 field.
                              case(rs2f)
                                  0: e.FPUControlE = FCVT_W_S;
                                  1: e.FPUControlE = FCVT_WU_S;
                                  2: e.FPUControlE = FCVT_L_S;
                                  default: e.FPUControlE = FCVT_LU_S;
                              endcase
                              e.RegWriteE = 1;
                              e.MoveOperationE = FPUToReg;
                              uses_rm = 1;
                          end
                5'b11100: if(rs2f == 0)
                              // Selects the floating-point move or compare operation by the funct3 field.
                              case(f3)
                                  3'b000: if(!dbl || IS_RV64)
                                          begin
                                              e.FPUControlE = FMV_X_S;
                                              e.RegWriteE = 1;
                                              e.MoveOperationE = FPUToReg;
                                          end
                                  3'b001: begin
                                              e.FPUControlE = FCLASS_S;
                                              e.RegWriteE = 1;
                                              e.MoveOperationE = FPUToReg;
                                          end
                              endcase
                5'b10100: case(f3)
                              3'b010: begin
                                          e.FPUControlE = FEQ_S;
                                          e.RegWriteE = 1;
                                          e.MoveOperationE = FPUToReg;
                                      end
                              3'b001: begin
                                          e.FPUControlE = FLT_S;
                                          e.RegWriteE = 1;
                                          e.MoveOperationE = FPUToReg;
                                      end
                              3'b000: begin
                                          e.FPUControlE = FLE_S;
                                          e.RegWriteE = 1;
                                          e.MoveOperationE = FPUToReg;
                                      end
                          endcase
                5'b11010: if((rs2f inside {0, 1}) || (IS_RV64 && (rs2f inside {2, 3})))
                          begin
                              // Selects the integer to floating-point conversion from the rs2 field.
                              case(rs2f)
                                  0: e.FPUControlE = FCVT_S_W;
                                  1: e.FPUControlE = FCVT_S_WU;
                                  2: e.FPUControlE = FCVT_S_L;
                                  default: e.FPUControlE = FCVT_S_LU;
                              endcase
                              e.FPURegWriteE = 1;
                              e.MoveOperationE = RegToFPU;
                              uses_rm = 1;
                          end
                5'b11110: if((rs2f == 0) && (f3 == 3'b000) && (!dbl || IS_RV64))
                          begin
                              e.FPUControlE = FMV_S_X;
                              e.FPURegWriteE = 1;
                              e.MoveOperationE = RegToFPU;
                          end
            endcase
            if(e.FPUControlE == NOOPERATION)
                return 0;
            if(uses_rm && rm_reserved(f3, frm))
                return 0;
            e.FPUValidE = 1;
            return 1;
        endfunction:fp_decode

        // Emits the expected item for t and then updates the reference model.
        virtual function void write (decode_item t);
            decode_item exp;
            if(!t.rst)
            begin
                bubble(q);
                decode_regs.reset();
            end

            exp = decode_item::type_id::create("exp");
            exp.copy(q);
            exp.Rs1D = rs1_of(t.InstructionD);
            exp.Rs2D = rs2_of(t.InstructionD);
            exp.Rs1FD = fpr_t'(t.InstructionD[19:15]);
            exp.Rs2FD = fpr_t'(t.InstructionD[24:20]);
            exp.Rs3FD = fpr_t'(t.InstructionD[31:27]);
            exp.FpReadsD = (opcode_t'(t.InstructionD[6:0]) inside {FLOATING_PT, STORE_FP, FMADD, FMSUB, FNMSUB, FNMADD});
            if(shadow_input != null)
                exp.copy_inputs(shadow_input);
            exp_port.write(exp);

            if(t.rst)
            begin
                apply_wb(t);
                if(t.FlushE)
                begin
                    exc_cause_t held_cause = q.FetchExcCauseE;
                    bubble(q);
                    q.FetchExcCauseE = held_cause;
                end
                else if(!t.StallE)
                    decode(t, q);
                else
                begin
                    if(t.RegWriteW && (t.RdW != zero) && (t.RdW == q.Rs1E))
                        q.RD1E = t.ResultW;
                    if(t.RegWriteW && (t.RdW != zero) && (t.RdW == q.Rs2E))
                        q.RD2E = t.ResultW;
                end
            end
            if(!$cast(shadow_input, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to cast shadow input - check for type mismatches")
        endfunction:write

    endclass:decode_predictor

endpackage:decode_predictor_pkg

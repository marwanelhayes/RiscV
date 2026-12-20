// Used by decode_env_pkg.
package decode_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import decode_item_pkg::*;
    import shared_pkg::*;

    // Used by decode_env_pkg.
    class decode_subscriber extends uvm_subscriber #(decode_item);

        `uvm_component_utils(decode_subscriber)


        decode_item sub_item;

        typedef enum int {FP_OTHER, FP_FLW, FP_FSW, FP_OPFP, FP_FMA, FP_FLD, FP_FSD} fp_class_t;
        typedef enum int {RM_NONE, RM_STATIC_OK, RM_STATIC_RESERVED, RM_DYN_OK, RM_DYN_RESERVED} rm_class_t;
        typedef enum int {PCREL_NONE, PCREL_BRANCH, PCREL_JAL, PCREL_AUIPC} pcrel_class_t;
        fp_class_t fp_class;
        rm_class_t rm_class;
        pcrel_class_t pcrel_class;

        covergroup cvr_grp();

            opcode_cg: coverpoint sub_item.InstructionD[6:0] iff(sub_item.rst)
            {
                bins r_type      = {R_TYPE};
                bins load        = {LOAD};
                bins s_type      = {S_TYPE};
                bins b_type      = {B_TYPE};
                bins i_type      = {I_TYPE};
                bins jal         = {JAL};
                bins jalr        = {JALR};
                bins lui         = {LUI};
                bins auipc       = {AUIPC};
                bins misc_mem    = {MISC_MEM};
                bins op_imm_32   = {OP_IMM_32};
                bins op_32       = {OP_32};
                bins amo         = {AMO};
                bins csr         = {CSR};
                bins floating_pt = {FLOATING_PT};
                bins load_fp     = {LOAD_FP};
                bins store_fp    = {STORE_FP};
                bins fmadd       = {FMADD};
                bins fmsub       = {FMSUB};
                bins fnmsub      = {FNMSUB};
                bins fnmadd      = {FNMADD};
                bins other       = default;
            }

            IsCompressedD_cg: coverpoint sub_item.IsCompressedD iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            PcRel_cg: coverpoint pcrel_class iff(sub_item.rst)
            {
                bins branch = {PCREL_BRANCH};
                bins jal    = {PCREL_JAL};
                bins auipc  = {PCREL_AUIPC};
            }
            IsCompressed_x_PcRel_cx: cross IsCompressedD_cg, PcRel_cg;

            FetchExcHiD_cg: coverpoint sub_item.FetchExcHiD iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            AmoOpE_cg: coverpoint sub_item.AmoOpE iff(sub_item.rst && sub_item.ValidE && sub_item.AmoE && !sub_item.IllegaleInstructionE);

            ALUControlE_cg: coverpoint sub_item.ALUControlE iff(sub_item.rst)
            {
                bins op[] = {ADD, SUB, AND, OR, XOR, SLT, SLTU, SLL, SRL, SRA,
                             MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU};
            }

            FPUControlE_cg: coverpoint sub_item.FPUControlE iff(sub_item.rst)
            {
                bins op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S,
                             FSGNJX_S, FMIN_S, FMAX_S, FCVT_W_S, FCVT_WU_S, FMV_X_S,
                             FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                             FMV_S_X, NOOPERATION, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S,
                             FCVT_S_D, FCVT_D_S};
                bins op64[] = {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU} with (FINAL_DATA_WIDTH == 64);
            }

            FmtE_cg: coverpoint sub_item.FmtE iff(sub_item.rst && sub_item.FPUValidE)
            {
                bins s = {SINGLE};
                bins d = {DOUBLE};
            }
            FmtOp_cg: coverpoint sub_item.FPUControlE iff(sub_item.rst && sub_item.FPUValidE)
            {
                bins op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                             FCVT_W_S, FCVT_WU_S, FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                             FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
            }
            FmtMove_cg: coverpoint sub_item.FmtE iff(sub_item.rst && sub_item.FPUValidE && (sub_item.FPUControlE inside {FMV_X_S, FMV_S_X}))
            {
                bins s = {SINGLE};
                bins d = {DOUBLE} with (FINAL_DATA_WIDTH == 64);
            }

            CsrOperationE_cg: coverpoint sub_item.CsrOperationE iff(sub_item.rst)
            {
                bins op[] = {csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci, system};
            }
            CsrIndexE_cg: coverpoint sub_item.CsrIndexE iff(sub_item.rst)
            {
                bins idx[] = {fflags, frm, fcsr, mstatus, misa, medeleg, mideleg, mie,
                              mtvec, mscratch, mepc, mcause, mtval, mip, mcycle, cycle,
                              mhartid, mvendorid};
            }

            SelectorE_cg: coverpoint sub_item.SelectorE iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            MoveOperationE_cg: coverpoint sub_item.MoveOperationE iff(sub_item.rst)
            {
                bins fpu_to_reg = {FPUToReg};
                bins reg_to_fpu = {RegToFPU};
                bins fpu_to_fpu = {FPUToFPU};
            }
            RoundModeE_cg: coverpoint sub_item.RoundModeE iff(sub_item.rst)
            {
                bins rne = {RNE};
                bins rtz = {RTZ};
                bins rdn = {RDN};
                bins rup = {RUP};
                bins rmm = {RMM};
                bins dyn = {DYN};
            }

            funct3E_cg: coverpoint sub_item.funct3E iff(sub_item.rst)
            {
                bins f[] = {[0:7]};
            }

            RegWriteE_cg: coverpoint sub_item.RegWriteE iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            FPURegWriteE_cg: coverpoint sub_item.FPURegWriteE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            MemWriteE_cg: coverpoint sub_item.MemWriteE iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            BranchE_cg: coverpoint sub_item.BranchE iff(sub_item.rst)           { bins lo = {0}; bins hi = {1}; }
            JumpE_cg: coverpoint sub_item.JumpE iff(sub_item.rst)               { bins lo = {0}; bins hi = {1}; }
            ALUSrcE_cg: coverpoint sub_item.ALUSrcE iff(sub_item.rst)           { bins lo = {0}; bins hi = {1}; }
            CsrAccessE_cg: coverpoint sub_item.CsrAccessE iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            EcallE_cg: coverpoint sub_item.EcallE iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }
            EbreakE_cg: coverpoint sub_item.EbreakE iff(sub_item.rst)           { bins lo = {0}; bins hi = {1}; }
            MRetE_cg: coverpoint sub_item.MRetE iff(sub_item.rst)               { bins lo = {0}; bins hi = {1}; }
            WfiE_cg: coverpoint sub_item.WfiE iff(sub_item.rst)                 { bins lo = {0}; bins hi = {1}; }
            SFenceVmaE_cg: coverpoint sub_item.SFenceVmaE iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            IllegaleInstructionE_cg: coverpoint sub_item.IllegaleInstructionE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            StallE_cg: coverpoint sub_item.StallE iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }
            ValidE_cg: coverpoint sub_item.ValidE iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }
            FlushE_cg: coverpoint sub_item.FlushE iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }
            FPUValidE_cg: coverpoint sub_item.FPUValidE iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            RegWriteW_cg: coverpoint sub_item.RegWriteW iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            FPURegWriteW_cg: coverpoint sub_item.FPURegWriteW iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            FpLoadE_cg: coverpoint sub_item.FpLoadE iff(sub_item.rst)           { bins lo = {0}; bins hi = {1}; }
            FpStoreE_cg: coverpoint sub_item.FpStoreE iff(sub_item.rst)         { bins lo = {0}; bins hi = {1}; }
            FpReadsD_cg: coverpoint sub_item.FpReadsD iff(sub_item.rst)         { bins lo = {0}; bins hi = {1}; }
            Rs3FD_cg: coverpoint sub_item.Rs3FD iff(sub_item.rst);

            FpMemWidth_cg: coverpoint sub_item.InstructionD[14:12] iff(sub_item.rst && (fp_class inside {FP_FLW, FP_FSW, FP_FLD, FP_FSD}))
            {
                bins w     = {3'b010};
                bins d     = {3'b011};
                bins other = {[3'b000:3'b001], [3'b100:3'b111]};
            }

            FsOff_cg: coverpoint sub_item.FsOff iff(sub_item.rst)               { bins fs_on = {0}; bins fs_off = {1}; }
            FpClass_cg: coverpoint fp_class iff(sub_item.rst && sub_item.ValidD && !sub_item.FlushE && !sub_item.StallE)
            {
                bins other = {FP_OTHER};
                bins flw   = {FP_FLW};
                bins fsw   = {FP_FSW};
                bins op_fp = {FP_OPFP};
                bins fma   = {FP_FMA};
                bins fld   = {FP_FLD};
                bins fsd   = {FP_FSD};
            }

            RmClass_cg: coverpoint rm_class iff(sub_item.rst && sub_item.ValidD && !sub_item.FlushE && !sub_item.StallE)
            {
                bins static_ok       = {RM_STATIC_OK};
                bins static_reserved = {RM_STATIC_RESERVED};
                bins dyn_ok          = {RM_DYN_OK};
                bins dyn_reserved    = {RM_DYN_RESERVED};
                ignore_bins not_rm   = {RM_NONE};
            }

            Rs1D_cg: coverpoint sub_item.Rs1D iff(sub_item.rst);
            Rs2D_cg: coverpoint sub_item.Rs2D iff(sub_item.rst);
            RdW_cg: coverpoint sub_item.RdW iff(sub_item.rst)
            {
                ignore_bins x0 = {zero};
            }

            opcode_x_Selector_cx: cross opcode_cg, SelectorE_cg;
            FsOff_x_FpClass_cx: cross FsOff_cg, FpClass_cg;
            FmtE_x_FmtOp_cx: cross FmtE_cg, FmtOp_cg;
            RmClass_x_FpClass_cx: cross RmClass_cg, FpClass_cg
            {
                ignore_bins no_rm_class = binsof(FpClass_cg.other) || binsof(FpClass_cg.flw) || binsof(FpClass_cg.fsw) ||
                                          binsof(FpClass_cg.fld) || binsof(FpClass_cg.fsd);
            }

        endgroup:cvr_grp

        // Constructs the decode_subscriber component with its name and parent.
        function new (string name = "decode_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        // Classifies the decoded instruction and samples the coverage groups.
        virtual function void write (T t);
            sub_item = t;
            fp_class = FP_OTHER;
            rm_class = RM_NONE;
            pcrel_class = PCREL_NONE;
            // Classifies the PC-relative instruction kind from the opcode.
            case(opcode_t'(t.InstructionD[6:0]))
                B_TYPE: pcrel_class = PCREL_BRANCH;
                JAL:    pcrel_class = PCREL_JAL;
                AUIPC:  pcrel_class = PCREL_AUIPC;
                default: ;
            endcase
            // Classifies the FP instruction and rounding-mode classes from the opcode, funct3 and funct7 fields.
            case(opcode_t'(t.InstructionD[6:0]))
                LOAD_FP:
                begin
                    fp_class = FP_FLW;
                    if(t.InstructionD[14:12] == 3'b011)
                        fp_class = FP_FLD;
                end
                STORE_FP:
                begin
                    fp_class = FP_FSW;
                    if(t.InstructionD[14:12] == 3'b011)
                        fp_class = FP_FSD;
                end
                FMADD, FMSUB, FNMSUB, FNMADD:
                begin
                    fp_class = FP_FMA;
                    rm_class = RM_STATIC_OK;
                end
                FLOATING_PT:
                begin
                    fp_class = FP_OPFP;
                    if(t.InstructionD[31:25] inside {7'b0000000, 7'b0000100, 7'b0001000, 7'b0001100, 7'b0101100, 7'b1100000, 7'b1101000,
                                                        7'b0000001, 7'b0000101, 7'b0001001, 7'b0001101, 7'b0101101, 7'b1100001, 7'b1101001,
                                                        7'b0100000, 7'b0100001})
                        rm_class = RM_STATIC_OK;
                end
                default: ;
            endcase
            if(rm_class != RM_NONE)
            begin
                if(t.InstructionD[14:12] inside {3'b101, 3'b110})
                    rm_class = RM_STATIC_RESERVED;
                else if(t.InstructionD[14:12] == 3'b111)
                    rm_class = (t.Frm inside {3'b101, 3'b110, 3'b111}) ? RM_DYN_RESERVED : RM_DYN_OK;
            end
            cvr_grp.sample();
        endfunction

    endclass:decode_subscriber

endpackage: decode_subscriber_pkg

// Used by execute_env_pkg.
package execute_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import execute_item_pkg::*;
    import shared_pkg::*;

    typedef enum int {OPC_ZERO, OPC_ONE, OPC_NEG_ONE, OPC_MIN, OPC_MAX, OPC_ALT01, OPC_ALT10, OPC_OTHER} operand_class_t;

    // Used by execute_env_pkg.
    class execute_subscriber extends uvm_subscriber #(execute_item);

        `uvm_component_param_utils(execute_subscriber)


        execute_item sub_item;
        bit active;

        typedef enum int {CTRL_NONE, CTRL_BRANCH_TAKEN, CTRL_JUMP, CTRL_TRAP} ctrl_class_t;
        ctrl_class_t ctrl_class;

        typedef enum int {BOX_NA, BOX_BOXED, BOX_UNBOXED} box_class_t;
        typedef enum int {FPD_NONE, FPD_LOAD_ALIGNED, FPD_LOAD_WORD, FPD_LOAD_UNALIGNED,
                          FPD_STORE_ALIGNED, FPD_STORE_WORD, FPD_STORE_UNALIGNED} fpd_class_t;
        box_class_t box_a, box_b, box_c;
        fpd_class_t fpd_class;

        covergroup operand_corners_cg with function sample (operand_class_t a, operand_class_t b, int op);
            CornerA_cg: coverpoint a { bins c[] = {[OPC_ZERO:OPC_ALT10]}; }
            CornerB_cg: coverpoint b { bins c[] = {[OPC_ZERO:OPC_ALT10]}; }
            CornerOp_cg: coverpoint op
            {
                bins full[]   = {int'(ADD), int'(SUB), int'(AND), int'(OR), int'(XOR), int'(SLT), int'(SLTU), int'(SLL), int'(SRL),
                                 int'(SRA), int'(MUL), int'(MULH), int'(MULHSU), int'(MULHU), int'(DIV), int'(DIVU), int'(REM), int'(REMU)};
                bins branch[] = {256, 257, 260, 261, 262, 263};
                bins word[]   = {[512:513], [519:522], [526:529]} with (item > ((FINAL_DATA_WIDTH == 64) ? 0 : 1023));
            }
            CornerA_x_Op_cx: cross CornerA_cg, CornerOp_cg;
            CornerB_x_Op_cx: cross CornerB_cg, CornerOp_cg;
        endgroup:operand_corners_cg

        covergroup cvr_grp();

            ALUControlE_cg: coverpoint sub_item.ALUControlE iff(sub_item.rst)
            {
                bins op[] = {ADD, SUB, AND, OR, XOR, SLT, SLTU, SLL, SRL, SRA,
                             MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU};
            }

            funct3E_cg: coverpoint sub_item.funct3E iff(sub_item.rst)
            {
                bins f[] = {[0:7]};
            }

            BranchE_cg: coverpoint sub_item.BranchE iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }
            JumpE_cg: coverpoint sub_item.JumpE iff(sub_item.rst)            { bins lo = {0}; bins hi = {1}; }
            RegWriteE_cg: coverpoint sub_item.RegWriteE iff(sub_item.rst)    { bins lo = {0}; bins hi = {1}; }
            FPURegWriteE_cg: coverpoint sub_item.FPURegWriteE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            CsrAccessE_cg: coverpoint sub_item.CsrAccessE iff(sub_item.rst)  { bins lo = {0}; bins hi = {1}; }
            ALUSrcE_cg: coverpoint sub_item.ALUSrcE iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }
            MemWriteE_cg: coverpoint sub_item.MemWriteE iff(sub_item.rst)    { bins lo = {0}; bins hi = {1}; }
            MRetE_cg: coverpoint sub_item.MRetE iff(sub_item.rst)            { bins lo = {0}; bins hi = {1}; }
            WfiE_cg: coverpoint sub_item.WfiE iff(sub_item.rst)              { bins lo = {0}; bins hi = {1}; }
            SFenceVmaE_cg: coverpoint sub_item.SFenceVmaE iff(sub_item.rst)  { bins lo = {0}; bins hi = {1}; }
            IsCompressedE_cg: coverpoint sub_item.IsCompressedE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            Ctrl_cg: coverpoint ctrl_class iff(sub_item.rst)
            {
                bins taken_branch = {CTRL_BRANCH_TAKEN};
                bins jump         = {CTRL_JUMP};
                bins trap         = {CTRL_TRAP};
            }
            IsCompressed_x_Ctrl_cx: cross IsCompressedE_cg, Ctrl_cg;
            FetchExcHiE_cg: coverpoint sub_item.FetchExcHiE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            TargetBit1_cg: coverpoint sub_item.PCTargetE[1] iff(sub_item.rst && sub_item.PCSrcE)
            {
                bins even     = {0};
                bins halfword = {1};
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)      { bins lo = {0}; bins hi = {1}; }
            TLBFlushAnyVA_cg: coverpoint sub_item.TLBFlushAnyVA iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            TLBFlushAnyAsid_cg: coverpoint sub_item.TLBFlushAnyAsid iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            Flush_x_Any_cx: cross TLBFlush_cg, TLBFlushAnyVA_cg, TLBFlushAnyAsid_cg;
            SatpMode_cg: coverpoint 4'(sub_item.SatpMode) iff(sub_item.rst)
            {
                bins bare = {0};
                bins sv32 = {[0:15]} with (item == 1 && FINAL_DATA_WIDTH == 32);
                bins sv39 = {[0:15]} with (item == 8 && FINAL_DATA_WIDTH == 64);
                bins sv48 = {[0:15]} with (item == 9 && FINAL_DATA_WIDTH == 64);
                bins sv57 = {[0:15]} with (item == 10 && FINAL_DATA_WIDTH == 64);
            }
            SfenceFwdA_cg: coverpoint (sub_item.ForwardAE != 0) iff(sub_item.rst && sub_item.SFenceVmaE) { bins no = {0}; bins yes = {1}; }
            SfenceFwdB_cg: coverpoint (sub_item.ForwardBE != 0) iff(sub_item.rst && sub_item.SFenceVmaE) { bins no = {0}; bins yes = {1}; }
            SatpFwdA_cg:   coverpoint (sub_item.ForwardAE != 0) iff(sub_item.rst && sub_item.CsrAccessE && sub_item.CsrIndexE == satp) { bins no = {0}; bins yes = {1}; }
            SatpAsid_cg: coverpoint sub_item.SatpAsid iff(sub_item.rst) { bins zero = {0}; bins ones = {'1}; bins other = default; }
            MStatusSUM_cg: coverpoint sub_item.MStatusSUM iff(sub_item.rst)  { bins lo = {0}; bins hi = {1}; }
            MStatusMXR_cg: coverpoint sub_item.MStatusMXR iff(sub_item.rst)  { bins lo = {0}; bins hi = {1}; }
            WfiStallE_cg: coverpoint sub_item.WfiStallE iff(sub_item.rst)    { bins lo = {0}; bins hi = {1}; }
            EcallE_cg: coverpoint sub_item.EcallE iff(sub_item.rst)          { bins lo = {0}; bins hi = {1}; }
            EbreakE_cg: coverpoint sub_item.EbreakE iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }
            IllegaleInstructionE_cg: coverpoint sub_item.IllegaleInstructionE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            TimerInterrupt_cg: coverpoint sub_item.TimerInterrupt iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            SoftwareInterrupt_cg: coverpoint sub_item.SoftwareInterrupt iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            ExternalInterrupt_cg: coverpoint sub_item.ExternalInterrupt iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            FPUValidE_cg: coverpoint sub_item.FPUValidE iff(sub_item.rst)    { bins lo = {0}; bins hi = {1}; }

            ForwardAE_cg: coverpoint sub_item.ForwardAE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }
            ForwardBE_cg: coverpoint sub_item.ForwardBE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }

            ForwardFloatingAE_cg: coverpoint sub_item.ForwardFloatingAE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }
            ForwardFloatingBE_cg: coverpoint sub_item.ForwardFloatingBE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }

            ForwardFloatingCE_cg: coverpoint sub_item.ForwardFloatingCE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }
            FmaOp_cg: coverpoint sub_item.FPUControlE iff(sub_item.rst && sub_item.FPUValidE)
            {
                bins fmadd  = {FMADD_S};
                bins fmsub  = {FMSUB_S};
                bins fnmsub = {FNMSUB_S};
                bins fnmadd = {FNMADD_S};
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
            FmtLong_cg: coverpoint sub_item.FmtE iff(sub_item.rst && sub_item.FPUValidE && (sub_item.FPUControlE inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU}))
            {
                bins s = {SINGLE} with (FINAL_DATA_WIDTH == 64);
                bins d = {DOUBLE} with (FINAL_DATA_WIDTH == 64);
            }

            BoxA_cg: coverpoint box_a iff(sub_item.rst) { bins boxed = {BOX_BOXED}; bins unboxed = {BOX_UNBOXED}; }
            BoxB_cg: coverpoint box_b iff(sub_item.rst) { bins boxed = {BOX_BOXED}; bins unboxed = {BOX_UNBOXED}; }
            BoxC_cg: coverpoint box_c iff(sub_item.rst) { bins boxed = {BOX_BOXED}; bins unboxed = {BOX_UNBOXED}; }

            FpDAddr_cg: coverpoint fpd_class iff(sub_item.rst)
            {
                bins load_aligned    = {FPD_LOAD_ALIGNED};
                bins load_word       = {FPD_LOAD_WORD};
                bins load_unaligned  = {FPD_LOAD_UNALIGNED};
                bins store_aligned   = {FPD_STORE_ALIGNED};
                bins store_word      = {FPD_STORE_WORD};
                bins store_unaligned = {FPD_STORE_UNALIGNED};
                ignore_bins none     = {FPD_NONE};
            }

            FpLoadE_cg: coverpoint sub_item.FpLoadE iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }
            FpStoreE_cg: coverpoint sub_item.FpStoreE iff(sub_item.rst)      { bins lo = {0}; bins hi = {1}; }
            FpLoadM_cg: coverpoint sub_item.FpLoadM iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }

            FpFlagsM_cg: coverpoint sub_item.FpFlagsM iff(sub_item.rst)
            {
                bins none  = {5'b00000};
                bins nx    = {5'b00001};
                bins uf_nx = {5'b00011};
                bins of_nx = {5'b00101};
                bins dz    = {5'b01000};
                bins nv    = {5'b10000};
                illegal_bins impossible = default;
            }

            FsOff_cg: coverpoint sub_item.FsOff iff(sub_item.rst)            { bins fs_on = {0}; bins fs_off = {1}; }
            FpCsrAccess_cg: coverpoint sub_item.CsrIndexE iff(sub_item.rst && sub_item.CsrAccessE)
            {
                bins b_fflags = {fflags};
                bins b_frm    = {frm};
                bins b_fcsr   = {fcsr};
            }
            Frm_cg: coverpoint sub_item.Frm iff(sub_item.rst) { bins legal[] = {[0:4]}; }

            CsrOperationE_cg: coverpoint sub_item.CsrOperationE iff(sub_item.rst)
            {
                bins op[] = {csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci, system};
            }
            CsrIndexE_cg: coverpoint sub_item.CsrIndexE iff(sub_item.rst)
            {
                bins idx[] = {fflags, frm, fcsr, mstatus, misa, medeleg, mideleg, mie,
                              mtvec, mscratch, mepc, mcause, mtval, mip, mcycle, cycle,
                              mhartid, mvendorid, mcounteren, time_csr, satp};
            }

            SelectorE_cg: coverpoint sub_item.SelectorE iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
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
            RoundModeE_cg: coverpoint sub_item.RoundModeE iff(sub_item.rst)
            {
                bins rne = {RNE};
                bins rtz = {RTZ};
                bins rdn = {RDN};
                bins rup = {RUP};
                bins rmm = {RMM};
                bins dyn = {DYN};
            }
            MoveOperationE_cg: coverpoint sub_item.MoveOperationE iff(sub_item.rst)
            {
                bins fpu_to_reg = {FPUToReg};
                bins reg_to_fpu = {RegToFPU};
                bins fpu_to_fpu = {FPUToFPU};
            }

            Rs1E_cg: coverpoint sub_item.Rs1E iff(sub_item.rst);
            RdE_cg: coverpoint sub_item.RdE iff(sub_item.rst)
            {
                ignore_bins x0 = {zero};
            }

            PCSrcE_cg: coverpoint sub_item.PCSrcE iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            RegWriteM_cg: coverpoint sub_item.RegWriteM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            MemWriteM_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            AmoOpM_cg: coverpoint sub_item.AmoOpM iff(sub_item.rst && sub_item.AmoM);
            TrapIsSet_cg: coverpoint sub_item.TrapIsSet iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            SelectorM_cg: coverpoint sub_item.SelectorM iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }

            RD1E_cg: coverpoint sub_item.RD1E[$bits(sub_item.RD1E)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            RD2E_cg: coverpoint sub_item.RD2E[$bits(sub_item.RD2E)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            SignImmE_cg: coverpoint sub_item.SignImmE[$bits(sub_item.SignImmE)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            ALUOutM_cg: coverpoint sub_item.ALUOutM[$bits(sub_item.ALUOutM)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            WriteDataM_cg: coverpoint sub_item.WriteDataM[$bits(sub_item.WriteDataM)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }

            FmaOp_x_ForwardC_cx: cross FmaOp_cg, ForwardFloatingCE_cg;
            FmtE_x_FmtOp_cx: cross FmtE_cg, FmtOp_cg;
            BoxA_x_ForwardA_cx: cross BoxA_cg, ForwardFloatingAE_cg;
            BoxB_x_ForwardB_cx: cross BoxB_cg, ForwardFloatingBE_cg;
            BoxC_x_ForwardC_cx: cross BoxC_cg, ForwardFloatingCE_cg;
            FpStore_x_ForwardB_cx: cross FpStoreE_cg, ForwardFloatingBE_cg
            {
                ignore_bins not_store = binsof(FpStoreE_cg.lo);
            }
            FsOff_x_FpCsr_cx: cross FsOff_cg, FpCsrAccess_cg;
            ALUControl_x_funct3_cx: cross ALUControlE_cg, funct3E_cg;

            funct3_x_Branch_cx: cross funct3E_cg, BranchE_cg
            {
                illegal_bins reserved = binsof(funct3E_cg) intersect {2, 3} && binsof(BranchE_cg.hi);
            }

            ForwardA_x_ForwardB_cx: cross ForwardAE_cg, ForwardBE_cg;

            RegWrite_x_FPURegWrite_cx: cross RegWriteE_cg, FPURegWriteE_cg
            {
                ignore_bins both_low  = binsof(RegWriteE_cg.lo) && binsof(FPURegWriteE_cg.lo);
                ignore_bins both_high = binsof(RegWriteE_cg.hi) && binsof(FPURegWriteE_cg.hi);
            }

        endgroup:cvr_grp

        covergroup misaligned with function sample (bit atomic, amo_op_t op, bit write, bit trap);
            Atomic_cg: coverpoint atomic { bins plain = {0}; bins atom = {1}; }
            Op_cg: coverpoint op iff(atomic)
            {
                bins lr  = {AMO_LR};
                bins sc  = {AMO_SC};
                bins amo = {AMO_ADD, AMO_SWAP, AMO_XOR, AMO_OR, AMO_AND, AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU};
            }
            Write_cg: coverpoint write { bins load = {0}; bins store = {1}; }
            Trap_cg: coverpoint trap { bins no_trap = {0}; bins trap = {1}; }
        endgroup:misaligned

        // Constructs the execute_subscriber component with its name and parent.
        function new (string name = "execute_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
            misaligned = new();
            if(!uvm_config_db #(bit)::get(this, "", "ACTIVE", active))
                active = 0;
            if(active)
                operand_corners_cg = new();
        endfunction

        // FP operand view of the EX instruction: the value after forwarding, and the FLD / FSD address class
        function void classify_fp(T t);
            logic [63:0] fa, fb, fc;
            logic [FINAL_DATA_WIDTH-1:0] addr;
            bit read_a, read_b, read_c, s_op;
            fa = (t.ForwardFloatingAE == 2'b01) ? t.FPUOutW : (t.ForwardFloatingAE == 2'b10) ? t.FPUOutM : t.RD1FE;
            fb = (t.ForwardFloatingBE == 2'b01) ? t.FPUOutW : (t.ForwardFloatingBE == 2'b10) ? t.FPUOutM : t.RD2FE;
            fc = (t.ForwardFloatingCE == 2'b01) ? t.FPUOutW : (t.ForwardFloatingCE == 2'b10) ? t.FPUOutM : t.RD3FE;
            s_op = t.rst && t.ValidE && t.FPUValidE && (t.FmtE == SINGLE);
            read_a = (s_op && !(t.FPUControlE inside {FCVT_S_D, FMV_X_S, FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU, FMV_S_X})) ||
                     (t.rst && t.ValidE && t.FPUValidE && (t.FPUControlE == FCVT_D_S));
            read_b = s_op && (t.FPUControlE inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                                                   FEQ_S, FLT_S, FLE_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S});
            read_c = s_op && (t.FPUControlE inside {FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S});
            box_a = BOX_NA;
            box_b = BOX_NA;
            box_c = BOX_NA;
            if(read_a)
                box_a = (fa[63:32] == 32'hFFFF_FFFF) ? BOX_BOXED : BOX_UNBOXED;
            if(read_b)
                box_b = (fb[63:32] == 32'hFFFF_FFFF) ? BOX_BOXED : BOX_UNBOXED;
            if(read_c)
                box_c = (fc[63:32] == 32'hFFFF_FFFF) ? BOX_BOXED : BOX_UNBOXED;
            fpd_class = FPD_NONE;
            if(t.rst && t.ValidE && !t.StallE && (t.FpLoadE || t.FpStoreE) && (t.funct3E == 3'b011) && (t.ForwardAE == 3'b000))
            begin
                addr = t.RD1E + t.SignImmE;
                if(t.FpLoadE)
                begin
                    fpd_class = FPD_LOAD_UNALIGNED;
                    if(addr[2:0] == 3'b000)
                        fpd_class = FPD_LOAD_ALIGNED;
                    else if(addr[2:0] == 3'b100)
                        fpd_class = FPD_LOAD_WORD;
                end
                else
                begin
                    fpd_class = FPD_STORE_UNALIGNED;
                    if(addr[2:0] == 3'b000)
                        fpd_class = FPD_STORE_ALIGNED;
                    else if(addr[2:0] == 3'b100)
                        fpd_class = FPD_STORE_WORD;
                end
            end
        endfunction:classify_fp

        // Returns the corner class of an operand at XLEN, or of its low word for a word operation.
        function operand_class_t operand_class(logic [63:0] v, bit word);
            logic [63:0] m, x;
            m = 64'hFFFF_FFFF_FFFF_FFFF >> (64 - (word ? 32 : FINAL_DATA_WIDTH));
            x = v & m;
            if(x == 0)
                return OPC_ZERO;
            if(x == 1)
                return OPC_ONE;
            if(x == m)
                return OPC_NEG_ONE;
            if(x == (m >> 1) + 64'd1)
                return OPC_MIN;
            if(x == (m >> 1))
                return OPC_MAX;
            if(x == (m & 64'h5555_5555_5555_5555))
                return OPC_ALT01;
            if(x == (m & 64'hAAAA_AAAA_AAAA_AAAA))
                return OPC_ALT10;
            return OPC_OTHER;
        endfunction:operand_class

        // Classifies the executed control operation and samples the coverage groups.
        virtual function void write (T t);
            int unsigned size_m;
            sub_item = t;
            ctrl_class = CTRL_NONE;
            if(t.TrapIsSet)
                ctrl_class = CTRL_TRAP;
            else if(t.PCSrcE && t.JumpE)
                ctrl_class = CTRL_JUMP;
            else if(t.PCSrcE && t.BranchE)
                ctrl_class = CTRL_BRANCH_TAKEN;
            classify_fp(t);
            cvr_grp.sample();
            if(active && t.rst && t.ValidE && (t.ForwardAE == 3'b000) && (t.ForwardBE == 3'b000) && !t.ALUSrcE && !t.FPUValidE &&
               (t.BranchE || (t.RegWriteE && (t.SelectorE == ALUToReg) && !t.AuipcE)))
                operand_corners_cg.sample(operand_class(64'(t.RD1E), t.WordOpE), operand_class(64'(t.RD2E), t.WordOpE),
                               t.BranchE ? (256 + int'(t.funct3E)) : ((t.WordOpE ? 512 : 0) + int'(t.ALUControlE)));
            if(t.MemReadM || t.MemWriteM)
            begin
                size_m = 1 << t.funct3M[1:0];
                if((t.ALUOutM & FINAL_DATA_WIDTH'(size_m - 1)) != 0)
                    misaligned.sample(t.AmoM, t.AmoOpM, t.MemWriteM, t.TrapIsSet);
            end
        endfunction

    endclass:execute_subscriber

endpackage: execute_subscriber_pkg

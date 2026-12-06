// =============================================================================
// execute_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// Execute stage functional coverage: one covergroup sampled on every monitored item.
//
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package execute_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import execute_item_pkg::*;
    import shared_pkg::*;

    class execute_subscriber extends uvm_subscriber #(execute_item);

        `uvm_component_param_utils(execute_subscriber)


        execute_item sub_item;

        // Control-flow class of the EX instruction (what consumes PCE/PCTargetE)
        typedef enum int {CTRL_NONE, CTRL_BRANCH_TAKEN, CTRL_JUMP, CTRL_TRAP} ctrl_class_t;
        ctrl_class_t ctrl_class;

        // ── Functional coverage model ────────────────────────────────────────
        // Sampled while out of reset (rst==1 is normal operation). Bins track
        // the randomised control inputs, forwarding selects, CSR/FPU control and
        // the key datapath outputs. Encodings ruled out by the item constraints
        // become ignore_bins so every defined bin is reachable.
        covergroup cvr_grp();

            // ALU operation (all eighteen ops; free when not branching).
            ALUControlE_cg: coverpoint sub_item.ALUControlE iff(sub_item.rst)
            {
                bins op[] = {ADD, SUB, AND, OR, XOR, SLT, SLTU, SLL, SRL, SRA,
                             MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU};
            }

            // funct3 field (all eight encodings).
            funct3E_cg: coverpoint sub_item.funct3E iff(sub_item.rst)
            {
                bins f[] = {[0:7]};
            }

            // Control / flag inputs.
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
            // C extension: instruction length x the control flow that consumes PCE
            IsCompressedE_cg: coverpoint sub_item.IsCompressedE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            Ctrl_cg: coverpoint ctrl_class iff(sub_item.rst)
            {
                bins taken_branch = {CTRL_BRANCH_TAKEN};
                bins jump         = {CTRL_JUMP};
                bins trap         = {CTRL_TRAP};
            }
            IsCompressed_x_Ctrl_cx: cross IsCompressedE_cg, Ctrl_cg;
            // Second-parcel fetch fault (tval = PC + 2)
            FetchExcHiE_cg: coverpoint sub_item.FetchExcHiE iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            // A taken target with bit 1 set is legal with IALIGN = 16 (Unpriv §27.1)
            TargetBit1_cg: coverpoint sub_item.PCTargetE[1] iff(sub_item.rst && sub_item.PCSrcE)
            {
                bins even     = {0};
                bins halfword = {1};
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)      { bins lo = {0}; bins hi = {1}; }
            TLBFlushAnyVA_cg: coverpoint sub_item.TLBFlushAnyVA iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            TLBFlushAnyAsid_cg: coverpoint sub_item.TLBFlushAnyAsid iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            Flush_x_Any_cx: cross TLBFlush_cg, TLBFlushAnyVA_cg, TLBFlushAnyAsid_cg;   // a trapped SFENCE.VMA does not flush
            SatpMode_cg: coverpoint 4'(sub_item.SatpMode) iff(sub_item.rst)
            {
                bins bare = {0};
                bins sv32 = {[0:15]} with (item == 1 && FINAL_DATA_WIDTH == 32);
                bins sv39 = {[0:15]} with (item == 8 && FINAL_DATA_WIDTH == 64);
                bins sv48 = {[0:15]} with (item == 9 && FINAL_DATA_WIDTH == 64);
                bins sv57 = {[0:15]} with (item == 10 && FINAL_DATA_WIDTH == 64);
            }
            // Forwarded operands: SFENCE.VMA rs1 / rs2 and the satp write value come through the forwarding muxes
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

            // Integer forwarding selects: 0 register, 1 WB, 2 MEM.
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

            // Floating forwarding selects (constrained != 2'b11).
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

            // Third FPR operand (FMA rs3): 0 register file, 1 WB, 2 MEM.
            ForwardFloatingCE_cg: coverpoint sub_item.ForwardFloatingCE iff(sub_item.rst)
            {
                bins no_fwd = {0};
                bins fwd1   = {1};
                bins fwd2   = {2};
            }
            // Which fused multiply-add is in EX (any other FPU op or non-FP is simply not sampled).
            FmaOp_cg: coverpoint sub_item.FPUControlE iff(sub_item.rst && sub_item.FPUValidE)
            {
                bins fmadd  = {FMADD_S};
                bins fmsub  = {FMSUB_S};
                bins fnmsub = {FNMSUB_S};
                bins fnmadd = {FNMADD_S};
            }

            // FLW / FSW in EX and the FLW still in M (its data comes from memory).
            FpLoadE_cg: coverpoint sub_item.FpLoadE iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }
            FpStoreE_cg: coverpoint sub_item.FpStoreE iff(sub_item.rst)      { bins lo = {0}; bins hi = {1}; }
            FpLoadM_cg: coverpoint sub_item.FpLoadM iff(sub_item.rst)        { bins lo = {0}; bins hi = {1}; }

            // FP flags of the op in M. Overflow always signals inexact, and the underflow flag is raised
            // only with inexact (IEEE 754-2019 §7.4, §7.5), so UF and OF never appear without NX.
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

            // mstatus.FS = Off (fcsr accesses trap) and the fcsr CSRs touched while Off.
            FsOff_cg: coverpoint sub_item.FsOff iff(sub_item.rst)            { bins fs_on = {0}; bins fs_off = {1}; }
            FpCsrAccess_cg: coverpoint sub_item.CsrIndexE iff(sub_item.rst && sub_item.CsrAccessE)
            {
                bins b_fflags = {fflags};
                bins b_frm    = {frm};
                bins b_fcsr   = {fcsr};
            }
            // frm as the CSR file reports it (only legal values 0..4 are written by this env's stimulus).
            Frm_cg: coverpoint sub_item.Frm iff(sub_item.rst) { bins legal[] = {[0:4]}; }

            // CSR operation / index.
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

            // Result selector.
            SelectorE_cg: coverpoint sub_item.SelectorE iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }

            // FPU operation / rounding / move type.
            FPUControlE_cg: coverpoint sub_item.FPUControlE iff(sub_item.rst)
            {
                bins op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S,
                             FSGNJX_S, FMIN_S, FMAX_S, FCVT_W_S, FCVT_WU_S, FMV_X_S,
                             FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                             FMV_S_X, NOOPERATION, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
                bins op64[] = {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU} with (FINAL_DATA_WIDTH == 64);   // RV64 only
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

            // Source / destination registers (RdE never zero).
            Rs1E_cg: coverpoint sub_item.Rs1E iff(sub_item.rst);
            RdE_cg: coverpoint sub_item.RdE iff(sub_item.rst)
            {
                ignore_bins x0 = {zero};
            }

            // Output controls.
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

            // Datapath operands / results - sign partition (reachable by random).
            RD1E_cg: coverpoint sub_item.RD1E[$bits(sub_item.RD1E)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            RD2E_cg: coverpoint sub_item.RD2E[$bits(sub_item.RD2E)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            SignImmE_cg: coverpoint sub_item.SignImmE[$bits(sub_item.SignImmE)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            ALUOutM_cg: coverpoint sub_item.ALUOutM[$bits(sub_item.ALUOutM)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            WriteDataM_cg: coverpoint sub_item.WriteDataM[$bits(sub_item.WriteDataM)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }

            // ── Crosses ──────────────────────────────────────────────────────
            // Every FMA against where rs3 comes from.
            FmaOp_x_ForwardC_cx: cross FmaOp_cg, ForwardFloatingCE_cg;
            // FSW data against its forwarding source (rs2 from the FPR file, WB or MEM).
            FpStore_x_ForwardB_cx: cross FpStoreE_cg, ForwardFloatingBE_cg
            {
                ignore_bins not_store = binsof(FpStoreE_cg.lo);
            }
            // fcsr CSR access while FS is Off (traps) and while it is on.
            FsOff_x_FpCsr_cx: cross FsOff_cg, FpCsrAccess_cg;
            // ALU op against funct3 (independent when not branching).
            ALUControl_x_funct3_cx: cross ALUControlE_cg, funct3E_cg;

            // funct3 (branch condition) against branch enable.
            funct3_x_Branch_cx: cross funct3E_cg, BranchE_cg
            {
                // funct3 010 / 011 are reserved BRANCH encodings (Unpriv §2.5): decode never issues them
                illegal_bins reserved = binsof(funct3E_cg) intersect {2, 3} && binsof(BranchE_cg.hi);
            }

            // Both forwarding selects together.
            ForwardA_x_ForwardB_cx: cross ForwardAE_cg, ForwardBE_cg;

            // Integer vs floating write enables are mutually exclusive
            // (CantEqualize), so only the opposite-polarity pairs are legal.
            RegWrite_x_FPURegWrite_cx: cross RegWriteE_cg, FPURegWriteE_cg
            {
                ignore_bins both_low  = binsof(RegWriteE_cg.lo) && binsof(FPURegWriteE_cg.lo);
                ignore_bins both_high = binsof(RegWriteE_cg.hi) && binsof(FPURegWriteE_cg.hi);
            }

        endgroup:cvr_grp

        // Misaligned memory accesses of the M instruction. A misaligned LR/SC/AMO*
        // faults in EX (Unpriv §13.2, §13.4); a misaligned plain load or store
        // succeeds in main memory (Unpriv §2.6), which execute_sva checks.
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

        function new (string name = "execute_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
            misaligned = new();
        endfunction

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
            cvr_grp.sample();
            // Address of the M instruction: ALUOutM for every load, store and AMO
            if(t.MemReadM || t.MemWriteM)
            begin
                size_m = 1 << t.funct3M[1:0];
                if((t.ALUOutM & FINAL_DATA_WIDTH'(size_m - 1)) != 0)
                    misaligned.sample(t.AmoM, t.AmoOpM, t.MemWriteM, t.TrapIsSet);
            end
        endfunction

    endclass:execute_subscriber

endpackage: execute_subscriber_pkg

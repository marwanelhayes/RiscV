// Used by execute_env_pkg.
package execute_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import execute_item_pkg::*;
    import riscv_iss_pkg::*;
    import flp_ref_pkg::*;

    // Used by execute_env_pkg.
    class execute_predictor extends base_predictor #(execute_item);

        `uvm_component_utils(execute_predictor)

        localparam int XL = FINAL_DATA_WIDTH;
        localparam int LOG_XL = $clog2(FINAL_DATA_WIDTH);
        typedef logic [XL-1:0] x_t;

        // Constructs the execute_predictor component with its name and parent.
        function new (string name = "execute_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        execute_item q;
        bit          exc_m;
        int          code_m;
        x_t          tval_m, csr_in_m;
        riscv_iss    csr;
        logic [63:0] fres_issued;
        x_t          dres_issued;
        bit          issued;
        bit          hold_fa, hold_fb, hold_fc;
        x_t          ires_issued;
        fflags_t     ff_issued;
        logic [63:0] held_fp_wb;
        bit          wfi_wait;
        localparam int FP_DONE_BOUND = 256;
        int unsigned fp_wait;

        // Creates the expected execute item and the CSR model, then clears the pipeline.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            q   = execute_item::type_id::create("q");
            csr = new();
            bubble(q);
        endfunction:build_phase

        // Clears the pipeline and the CSR model and resets the issue state on reset.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            bubble(q);
            csr.reset();
            fres_issued = '0;
            issued = 0;
            hold_fa = 0;
            hold_fb = 0;
            hold_fc = 0;
            ires_issued = '0;
            ff_issued = '0;
            wfi_wait = 0;
            csr.irq_ext = 0;
            csr.irq_tmr = 0;
            csr.irq_sw = 0;
            csr.irq_sext = 0;
            csr.mtime = '0;
        endtask:reset_phase

        // Clears the valid, write and selector controls of e to form a bubble.
        function void bubble(execute_item e);
            e.ValidM = 0;
            e.RegWriteM = 0;
            e.SelectorM = ALUToReg;
            e.MemWriteM = 0;
            e.MemReadM = 0;
            e.ALUOutM = '0;
            e.WriteDataM = '0;
            e.RdM = zero;
            e.funct3M = '0;
            e.PCPlus4M = '0;
            e.IsCompressedM = 0;
            e.RdFM = f0;
            e.FPUOutM = '0;
            e.FpStoreDataM = '0;
            e.FPURegWriteM = 0;
            e.FpLoadM = 0;
            e.FpFlagsM = '0;
            e.MoveOperationM = FPUToFPU;
            e.CsrIndexE = csr_index_t'(0);
            e.CsrAccessE = 0;
            e.MRetE = 0;
            e.SRetE = 0;
            e.WfiE = 0;
            e.SFenceVmaE = 0;
            e.FPUValidE = 0;
            exc_m = 0;
            code_m = 0;
            tval_m = '0;
            e.AmoM = 0;
            e.AmoOpM = AMO_ADD;
        endfunction:bubble

        // Sign-extends a 32-bit value to the full XLEN width.
        function automatic x_t sext32(logic [31:0] v);
            return x_t'(signed'(v));
        endfunction:sext32

        // Computes the ALU result for operation op, sign-extending word results when word is set.
        function automatic x_t alu(alu_operation_t op, x_t a, x_t b, bit word);
            logic [2:0] f3;
            // Maps each ALU operation to its funct3 encoding.
            case(op)
                MUL: f3 = 0;
                MULH: f3 = 1;
                MULHSU: f3 = 2;
                MULHU: f3 = 3;
                DIV: f3 = 4;
                DIVU: f3 = 5;
                REM: f3 = 6;
                REMU: f3 = 7;
                default: f3 = 0;
            endcase
            if(word)
            begin
                // Computes the word-width result for each ALU operation.
                case(op)
                    ADD:  return sext32(32'(a + b));
                    SUB:  return sext32(32'(a - b));
                    SLL:  return sext32(32'(a) << b[4:0]);
                    SRL:  return sext32(32'(a) >> b[4:0]);
                    SRA:  return sext32(32'($signed(32'(a)) >>> b[4:0]));
                    MUL:  return sext32(32'(a * b));
                    DIV, DIVU, REM, REMU: return csr.mul_div_w(f3, a[31:0], b[31:0]);
                    default: return '0;
                endcase
            end
            // Computes the full-width result for each ALU operation.
            case(op)
                ADD:  return a + b;
                SUB:  return a - b;
                AND:  return a & b;
                OR:   return a | b;
                XOR:  return a ^ b;
                SLT:  return ($signed(a) < $signed(b)) ? 1 : 0;
                SLTU: return (a < b) ? 1 : 0;
                SLL:  return a << b[LOG_XL-1:0];
                SRL:  return a >> b[LOG_XL-1:0];
                SRA:  return x_t'($signed(a) >>> b[LOG_XL-1:0]);
                MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU: return csr.mul_div(f3, a, b);
                default: return '0;
            endcase
        endfunction:alu

        // Returns whether the branch condition selected by f3 holds for operands a and b.
        function automatic bit branch_taken(logic [2:0] f3, x_t a, x_t b);
            // Evaluates the branch condition for each funct3 value.
            case(f3)
                3'b000: return a == b;
                3'b001: return a != b;
                3'b100: return $signed(a) <  $signed(b);
                3'b101: return $signed(a) >= $signed(b);
                3'b110: return a <  b;
                3'b111: return a >= b;
                default: return 0;
            endcase
        endfunction:branch_taken

        // Returns the access size in bytes for a load or store funct3 value.
        function automatic int unsigned access_size(logic [2:0] f3);
            return 1 << f3[1:0];
        endfunction:access_size

        // Computes the FP result and flags for operation op in format fmt on 64-bit FPR values.
        function automatic void fp_compute(flp_t fmt, fpu_operation_t op, round_mode_t rm,
                                           logic [63:0] a, logic [63:0] b, logic [63:0] c, logic [63:0] ia,
                                           output fflags_t ff, output logic [63:0] res, output logic [63:0] ires);
            logic [63:0] ua, ub, uc;
            ua = a;
            ub = b;
            uc = c;
            ff = '0;
            res = '0;
            ires = '0;
            if((fmt == SINGLE) && (op != FCVT_S_D) && (op != FMV_X_S))
            begin
                ua = 64'(nan_unbox(a));
                ub = 64'(nan_unbox(b));
                uc = 64'(nan_unbox(c));
            end
            if(op == FMV_X_S)
                ua = (fmt == SINGLE) ? 64'(a[31:0]) : a;
            if(op == FCVT_D_S)
                ua = 64'(nan_unbox(a));
            if(op == FCVT_S_D)
                res = fcvt_s_d(a, rm, ff);
            else if(op == FCVT_D_S)
                res = fcvt_d_s(ua, rm, ff);
            else
                flp_ref_compute_fmt(fmt, op, rm, ua, ub, uc, ia, ff, res, ires);
            if(fmt == SINGLE)
                res = nan_box(res[31:0]);
        endfunction:fp_compute

        // Emits the expected item for t and then updates the reference model.
        virtual function void write (execute_item t);
            execute_item exp;
            logic [63:0] fc, fb_raw;
            x_t ires_x;
            fflags_t ff_use;
            x_t csr_base, tvec, pce, res_m, srca, wdata, srcb, a_alu, result, target, addr, tval, csr_rv, wv, src;
            logic [63:0] fa, fb, fres;
            fflags_t ff;
            logic [63:0] fp_res;
            logic [63:0] ires;
            round_mode_t rm;
            logic [63:0] w64;
            logic [3:0] wr_mode;
            bit mode_ok, mode_change;
            bit taken, commit, exc, csr_legal, csr_illegal, csr_unpred, irq, wake, trap_taken, mret_taken, sret_taken, to_s, wr, minstret_written;
            int code, irq_code, trap_code;
            logic [1:0] priv;
            iss_commit_t dummy;

            if(!t.rst)
            begin
                bubble(q);
                csr.reset();
                fres_issued = '0;
                issued = 0;
                hold_fa = 0;
                hold_fb = 0;
                hold_fc = 0;
                wfi_wait = 0;
                csr.irq_ext = 0;
                csr.irq_tmr = 0;
                csr.irq_sw = 0;
                csr.irq_sext = 0;
                csr.mtime = '0;
            end

            pce   = t.PCPlus4E - (t.IsCompressedE ? x_t'(2) : x_t'(4));
            res_m = (t.SelectorM == PCToReg) ? t.PCPlus4M : (t.SelectorM == CSRToReg) ? t.CsrOutM : t.ALUOutM;
            // Selects the forwarded value for integer operand A.
            case(t.ForwardAE)
                3'b001: srca = t.ResultW;
                3'b010: srca = res_m;
                default: srca = t.RD1E;
            endcase
            // Selects the forwarded value for integer operand B.
            case(t.ForwardBE)
                3'b001: wdata = t.ResultW;
                3'b010: wdata = res_m;
                default: wdata = t.RD2E;
            endcase
            srcb  = t.ALUSrcE ? t.SignImmE : wdata;
            a_alu = t.AuipcE ? pce : srca;
            result = alu(t.ALUControlE, a_alu, srcb, t.WordOpE);
            if(t.ALUControlE inside {DIV, DIVU, REM, REMU})
            begin
                if(t.rst && t.ValidE && !q.ValidM && !issued)
                begin
                    dres_issued = result;
                    issued = 1;
                end
                result = dres_issued;
            end
            addr   = srca + t.SignImmE;

            // Selects the forwarded value for floating-point operand A.
            case(t.ForwardFloatingAE)
                2'b01: fa = t.FPUOutW;
                2'b10: fa = t.FPUOutM;
                default: fa = t.RD1FE;
            endcase
            // Selects the forwarded value for floating-point operand B.
            case(t.ForwardFloatingBE)
                2'b01: fb = t.FPUOutW;
                2'b10: fb = t.FPUOutM;
                default: fb = t.RD2FE;
            endcase
            // Selects the forwarded value for floating-point operand C.
            case(t.ForwardFloatingCE)
                2'b01: fc = t.FPUOutW;
                2'b10: fc = t.FPUOutM;
                default: fc = t.RD3FE;
            endcase
            fb_raw = fb;
            if(hold_fa)
                fa = held_fp_wb;
            if(hold_fb)
                fb = held_fp_wb;
            if(hold_fc)
                fc = held_fp_wb;
            rm = (t.RoundModeE == DYN) ? round_mode_t'(csr.frm) : t.RoundModeE;
            fp_compute(t.FmtE, t.FPUControlE, rm, fa, fb, fc, 64'(srca), ff, fp_res, ires);
            fres = fp_res;
            ires_x = x_t'(ires);
            if(t.rst && t.ValidE && t.FPUValidE && !q.ValidM && !issued)
            begin
                fres_issued = fres;
                ires_issued = ires_x;
                ff_issued = ff;
                issued = 1;
            end
            fres = fres_issued;
            ires_x = ires_issued;
            ff_use = ff_issued;
            if(!t.FPUValidE && !t.FPUDoneE)
            begin
                fres = '0;
                ires_x = '0;
            end
            if(!t.FPUValidE)
                ff_use = '0;
            if(t.MoveOperationE == FPUToReg)
                result = ires_x;

            target = t.JalrE ? ((srca + t.SignImmE) & ~x_t'(1)) : t.PCBranchE;
            taken  = (t.BranchE && branch_taken(t.funct3E, srca, srcb)) || t.JumpE;

            exc = 1;
            code = 0;
            tval = '0;
            if(t.FetchExcE)                                  
            begin 
                code = int'(t.FetchExcCauseE); 
                tval = t.FetchExcHiE ? (pce + x_t'(2)) : pce; 
            end
            else if(t.IllegaleInstructionE)                  
                code = 2;
            else if(t.EbreakE)                               
                code = 3;
            else if(t.EcallE)                                
                code = csr.ecall_code();
            else if((XL == 32) && (t.FpLoadE || t.FpStoreE) && (t.funct3E == 3'b011) && (addr[1:0] != 2'b00))
            begin
                code = int'(t.FpStoreE ? StoreAddrMisaligned : LoadAddrMisaligned);
                tval = addr;
            end
            else
                exc = 0;

            csr.dut_csr_rdata = '0;
            csr.time_sync();
            priv = csr.priv;
            csr_legal = csr.csr_read(q.CsrIndexE, csr_rv);
            csr.priv = 2'b11;
            void'(csr.csr_read(q.CsrIndexE, csr_rv));
            csr.priv = priv;
            // The read mux exposes these fields even when FS Off or XLEN makes the access illegal.
            case(q.CsrIndexE)
                fflags:              csr_rv = x_t'(csr.fflags);
                frm:                 csr_rv = x_t'(csr.frm);
                fcsr:                csr_rv = x_t'({csr.frm, csr.fflags});
                timeh_csr:           csr_rv = x_t'(csr.mtime[63:32]);
                minstreth, instreth: csr_rv = x_t'(csr.minstret[63:32]);
                default: ;
            endcase
            csr_unpred = (q.CsrIndexE inside {mcycle, cycle, mcycleh, cycleh});
            csr_illegal = (q.CsrAccessE && !csr_legal) || csr.sys_illegal(q.MRetE, q.SRetE, q.WfiE) ||
                          (q.SFenceVmaE && ((csr.priv == 2'b00) || ((csr.priv == 2'b01) && csr.mstatus_tvm)));

            irq_code = csr.irq_code(csr.irq_ext, csr.irq_tmr, csr.irq_sw, csr.irq_sext);
            irq  = (irq_code >= 0);
            wake = |(csr.mip_value() & csr.mie_value());
            commit     = q.ValidM && !t.StallM;
            trap_taken = commit && (irq || exc_m || t.DataExcM || csr_illegal);
            mret_taken = commit && q.MRetE && !trap_taken;
            sret_taken = commit && q.SRetE && !trap_taken;
            trap_code = irq ? irq_code : (csr_illegal ? 2 : (exc_m ? code_m : int'(t.DataExcCauseM)));
            to_s = csr.trap_to_s(irq, trap_code);

            src = (q.CsrOperationE inside {csrrwi, csrrsi, csrrci}) ? x_t'(q.Rs1E) : csr_in_m;
            wr  = (q.CsrOperationE inside {csrrw, csrrwi}) || (q.Rs1E != zero);
            csr_base = csr_rv;
            if(q.CsrIndexE == mip)
                csr_base[9] = csr.mip_seip_sw;
            // Selects the expected CSR result for each CSR operation.
            case(q.CsrOperationE)
                csrrw, csrrwi: wv = src;
                csrrs, csrrsi: wv = csr_base | src;
                default:       wv = csr_base & ~src;
            endcase
            w64         = 64'(wv);
            wr_mode     = (XL == 64) ? w64[63:60] : {3'b000, w64[31]};
            mode_ok     = (XL == 64) ? (wr_mode inside {4'd0, 4'd8, 4'd9, 4'd10}) : 1'b1;
            mode_change = commit && !trap_taken && q.CsrAccessE && wr && (q.CsrIndexE == satp) && mode_ok &&
                          (wr_mode != 4'(csr.satp_mode));

            exp = execute_item::type_id::create("exp");
            exp.copy(q);
            exp.PCSrcE       = t.ValidE && !t.StallE && taken && !exc;
            exp.PCTargetE    = target;
            exp.TrapIsSet    = trap_taken || mret_taken || sret_taken;
            exp.TrapTakenM   = trap_taken;
            exp.TrapPendingM = irq || exc_m;
            exp.SerializeM   = commit && !exp.TrapIsSet && (q.CsrAccessE || q.WfiE || q.SFenceVmaE);
            exp.TLBFlush     = commit && !trap_taken && (q.SFenceVmaE || mode_change);
            exp.TLBFlushAnyVA   = !q.SFenceVmaE || (csr_in_m == '0);
            exp.TLBFlushAnyAsid = !q.SFenceVmaE || (q.WriteDataM[MMU_ASID_W-1:0] == '0);
            exp.TLBFlushVPN  = csr_in_m[MMU_VPN_W+11:12];
            exp.TLBFlushAsid = q.WriteDataM[MMU_ASID_W-1:0];
            exp.chk_flush_op = q.ValidM && q.SFenceVmaE;
            exp.SatpMode     = csr.satp_mode;
            exp.SatpAsid     = csr.satp_asid;
            exp.SatpPpn      = csr.satp_ppn;
            exp.MStatusSUM   = csr.mstatus_sum;
            exp.MStatusMXR   = csr.mstatus_mxr;
            exp.CsrOutM      = csr_rv;
            exp.chk_csrout   = !csr_unpred;
            exp.FsOff        = (csr.mstatus_fs == 2'b00);
            exp.Frm          = csr.frm;
            exp.WfiStallE    = wfi_wait && !wake;
            if(trap_taken)
            begin
                tvec = to_s ? csr.stvec : csr.mtvec;
                exp.CsrOutPC = {tvec[XL-1:2], 2'b00};
                if(irq && (tvec[1:0] == 2'b01))
                    exp.CsrOutPC = {tvec[XL-1:2], 2'b00} + x_t'(4 * irq_code);
            end
            else
                exp.CsrOutPC = sret_taken ? csr.sepc : csr.mepc;
            exp_port.write(exp);

            if(!t.rst || !t.ValidE || !t.FPUValidE || t.FPUDoneE || exp.TrapIsSet || exp.SerializeM)
                fp_wait = 0;
            else if(!t.StallM)
            begin
                fp_wait++;
                if(fp_wait == FP_DONE_BOUND + 1)
                    `uvm_error(get_type_name(), $sformatf("FP operation %s not done after %0d unstalled cycles", t.FPUControlE.name(), FP_DONE_BOUND))
            end

            if(t.rst)
            begin
                minstret_written = 0;
                if(trap_taken)
                begin
                    csr.pc = q.PCPlus4M - (q.IsCompressedM ? x_t'(2) : x_t'(4));
                    csr.take_trap(dummy, irq, trap_code, (irq || csr_illegal) ? '0 : (exc_m ? tval_m : t.DataTvalM));
                end
                else if(mret_taken)
                    csr.do_mret();
                else if(sret_taken)
                    csr.do_sret();
                else if(commit && q.CsrAccessE)
                begin
                    if(wr)
                        minstret_written = csr.csr_write(q.CsrIndexE, wv);
                end
                if(commit && !trap_taken)
                begin
                    csr.fflags = csr.fflags | 5'({q.FpFlagsM.NV, q.FpFlagsM.DZ, q.FpFlagsM.OF, q.FpFlagsM.UF, q.FpFlagsM.NX});
                    if(q.FPURegWriteM || (q.FpFlagsM != '0))
                        csr.mstatus_fs = 2'b11;
                end
                if(commit && !trap_taken && !minstret_written)
                    csr.minstret = csr.minstret + 1;
                if(commit && q.WfiE && !trap_taken)
                    wfi_wait = 1;
                else if(wake)
                    wfi_wait = 0;

                hold_fa = q.ValidM && !t.StallM && !exp.TrapIsSet && !exp.SerializeM &&
                          t.ValidE && t.FPUValidE && !t.FPUDoneE && (t.ForwardFloatingAE == 2'b01);
                hold_fb = q.ValidM && !t.StallM && !exp.TrapIsSet && !exp.SerializeM &&
                          t.ValidE && t.FPUValidE && !t.FPUDoneE && (t.ForwardFloatingBE == 2'b01);
                hold_fc = q.ValidM && !t.StallM && !exp.TrapIsSet && !exp.SerializeM &&
                          t.ValidE && t.FPUValidE && !t.FPUDoneE && (t.ForwardFloatingCE == 2'b01);
                held_fp_wb = t.FPUOutW;
                if(!t.StallE || exp.TrapIsSet || exp.SerializeM)
                    issued = 0;

                if(!t.StallM)
                begin
                    csr.irq_ext = t.ExternalInterrupt;
                    csr.irq_tmr = t.TimerInterrupt;
                    csr.irq_sw = t.SoftwareInterrupt;
                    csr.irq_sext = t.SExternalInterrupt;
                    csr.mtime = t.MTime;
                end
                if(t.FlushM)
                    bubble(q);
                else if(!t.StallM)
                begin
                    q.copy_inputs(t);
                    exc_m = exc;
                    code_m = code;
                    tval_m = tval;
                    csr_in_m = srca;
                    q.ValidM = t.ValidE;
                    q.RegWriteM = t.RegWriteE;
                    q.SelectorM = t.SelectorE;
                    q.MemWriteM = t.MemWriteE;
                    q.MemReadM = t.MemReadE;
                    q.ALUOutM = result;
                    if(t.FpStoreE)
                        q.WriteDataM = x_t'(fb_raw);
                    else
                        q.WriteDataM = wdata;
                    q.RdM = t.RdE;
                    q.funct3M = t.funct3E;
                    q.PCPlus4M = t.PCPlus4E;
                    q.IsCompressedM = t.IsCompressedE;
                    q.RdFM = t.RdFE;
                    q.FPUOutM = fres;
                    q.FpStoreDataM = fb_raw;
                    q.FPURegWriteM = t.FPURegWriteE;
                    q.FpLoadM = t.FpLoadE;
                    q.FpFlagsM = ff_use;
                    q.MoveOperationM = t.MoveOperationE;
                    q.AmoM = t.AmoE;
                    q.AmoOpM = t.AmoOpE;
                end
            end
            execute_item::wfi_can_wake = csr.mie_meie || csr.mie_mtie || csr.mie_msie;
            execute_item::fs_off = (csr.mstatus_fs == 2'b00);
        endfunction:write

    endclass:execute_predictor

endpackage:execute_predictor_pkg

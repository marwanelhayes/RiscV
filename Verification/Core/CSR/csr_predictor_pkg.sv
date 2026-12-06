// =============================================================================
// csr_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the CSR file, built on the CSR state of the
// ISA golden model (riscv_iss_pkg), so CSR semantics are defined once, from
// the Privileged spec, for the CSR env, the execute env and the full-core
// checker.
//
// Every CSR output is combinational (the trap is taken in the same cycle):
//   - CsrOut   = read value of CsrIndex as the read mux gives it, whatever the
//     mode (cycle counters and missing CSRs, which trap, are not predicted;
//     time/timeh read MTime)
//   - TrapTaken = Commit && (enabled interrupt pending || exception), where an
//     interrupt is taken before the instruction (MEI > MSI > MTI; always
//     enabled below M) and an unknown CSR, a CSR above the current mode, a
//     U-mode counter read blocked by mcounteren, MRET outside M or WFI in U
//     with TW = 1, or an fcsr access with mstatus.FS = Off is an
//     illegal-instruction exception (an F opcode with FS = Off is decode's job)
//   - FsOff = (mstatus.FS == Off)
//   - fflags accrue (OR) the flags of an FP instruction, and FS becomes Dirty when it
//     wrote an FPR or raised a flag, when it commits without a trap (Unpriv §20.2,
//     Priv §3.1.6.7)
//   - TrapIsSet = TrapTaken || (Commit && mret)
//   - CsrOutPC = trap vector (vectored interrupts: base + 4*cause) or mepc
//   - PrivMode = current mode; WfiStall = WFI retired and no enabled
//     interrupt line (mip & mie) yet, regardless of mstatus.MIE and mode
// State changes when Commit is high and is then mirrored into the RAL; the
// privilege rules come from the ISA model's helpers (irq_code, sys_illegal,
// do_mret). WfiWait is the only state that changes without Commit.
// =============================================================================
package csr_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import csr_item_pkg::*;
    import csr_reg_block_pkg::*;
    import riscv_iss_pkg::*;

    class csr_predictor extends base_predictor #(csr_item);

        `uvm_component_utils(csr_predictor)

        localparam int XL = FINAL_DATA_WIDTH;
        localparam int S_SRC[3] = '{1, 5, 9};           // SSI, STI, SEI
        typedef logic [XL-1:0] x_t;

        // ── B3 coverage (model state at the cycle the item is sampled) ──────
        covergroup priv_cg with function sample(logic [1:0] mode, bit csr, csr_index_t idx, bit exists,
                                                logic [2:0] cen, bit trap, bit intr, int code,
                                                bit wfi, bit tw, int wake);
            mode_cp:    coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            csr_lvl_cp: coverpoint idx[9:8] iff(csr) { bins lvl[] = {[0:3]}; }
            exists_cp:  coverpoint exists iff(csr) { bins no = {0}; bins yes = {1}; }
            // CSR privilege field x mode x exists
            csr_priv_cx: cross mode_cp, csr_lvl_cp, exists_cp iff(csr)
            {
                ignore_bins no_h_csrs = binsof(csr_lvl_cp) intersect {2} && binsof(exists_cp.yes);   // no hypervisor CSRs
            }
            // User counter x its mcounteren bit x mode
            counter_cp: coverpoint idx iff(csr)
            {
                bins cy = {cycle, cycleh};
                bins tm = {time_csr, timeh_csr};
                bins ir = {instret, instreth};
            }
            cen_bit_cp: coverpoint (idx inside {cycle, cycleh} ? cen[0] : idx inside {time_csr, timeh_csr} ? cen[1] : cen[2]) iff(csr);
            counter_cx: cross counter_cp, cen_bit_cp, mode_cp iff(csr);
            // Exception cause / interrupt x mode
            exc_cp:  coverpoint code iff(trap && !intr) { bins c[] = {[0:11], 12, 13, 15}; }
            irq_cp:  coverpoint code iff(trap && intr) { bins c[] = {3, 7, 11}; }
            exc_cx:  cross mode_cp, exc_cp iff(trap && !intr);
            irq_cx:  cross mode_cp, irq_cp iff(trap && intr);
            // WFI x mode x TW x wake source (0 none, 1 MEI, 2 MSI, 3 MTI)
            tw_cp:   coverpoint tw iff(wfi);
            wake_cp: coverpoint wake iff(wfi) { bins w[] = {[0:3]}; }
            wfi_cx:  cross mode_cp, tw_cp, wake_cp iff(wfi);
        endgroup

        // mstatus.MPP written x MPP read back (WARL: 01/10 -> 00)
        covergroup mpp_cg with function sample(logic [1:0] wr, logic [1:0] rd);
            wr_cp: coverpoint wr { bins w[] = {[0:3]}; }
            rd_cp: coverpoint rd { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            mpp_cx: cross wr_cp, rd_cp
            {
                ignore_bins not_legal = (binsof(wr_cp) intersect {3} && !binsof(rd_cp.m)) ||
                                        (binsof(wr_cp) intersect {1} && !binsof(rd_cp.s)) ||
                                        (binsof(wr_cp) intersect {0, 2} && !binsof(rd_cp.u));
            }
        endgroup

        // B4 mode x delegation x enable, one sample per S-line (SSI/STI/SEI) that is pending
        // while the CSR instruction commits: mie bit, mideleg bit, the global enable the
        // line is subject to (SIE in S, always in U, never in M when delegated; MIE below M
        // always on, in M MIE, when routed to M) and whether it was the interrupt taken
        covergroup s_irq_cg with function sample(logic [1:0] mode, int src, bit ie, bit dlg, bit gie, bit taken);
            mode_cp:  coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            src_cp:   coverpoint src { bins ssi = {1}; bins sti = {5}; bins sei = {9}; }
            ie_cp:    coverpoint ie;
            dlg_cp:   coverpoint dlg;
            gie_cp:   coverpoint gie;
            taken_cp: coverpoint taken;
            irq_cx:   cross mode_cp, src_cp, ie_cp, dlg_cp, gie_cp, taken_cp
            {
                ignore_bins taken_not_ready = binsof(taken_cp) intersect {1} && (binsof(ie_cp) intersect {0} || binsof(gie_cp) intersect {0});
                ignore_bins m_not_deleg_gie = binsof(mode_cp.m) && binsof(dlg_cp) intersect {1} && binsof(gie_cp) intersect {1};   // delegated never enabled in M
                ignore_bins u_gie_low = binsof(mode_cp.u) && binsof(gie_cp) intersect {0};   // enabled below M, always
                ignore_bins s_gie_low = binsof(mode_cp.s) && binsof(dlg_cp) intersect {0} && binsof(gie_cp) intersect {0};   // M-routed is on in S
            }
        endgroup

        // B4 S trap entry (mode x delegated synchronous cause) and SRET (SPP x SPIE x SIE, TSR x mode)
        covergroup s_trap_cg with function sample(logic [1:0] mode, int code);
            mode_cp:  coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; }
            cause_cp: coverpoint code
            {
                bins c[] = {2, 3, 5, 7, 8, 9};
                // IALIGN = 16: cause 0 cannot occur (Unpriv §27.1); misaligned loads and stores succeed in
                // main memory, and misaligned I/O or LR/SC/AMO take access faults 5/7 (Unpriv §2.6, §13.4)
                illegal_bins misaligned = {0, 4, 6};
            }
            trap_cx:  cross mode_cp, cause_cp;
        endgroup
        covergroup sret_cg with function sample(bit spp, bit spie, bit sie, bit tsr, logic [1:0] mode, bit illegal);
            spp_cp:  coverpoint spp;
            spie_cp: coverpoint spie;
            sie_cp:  coverpoint sie;
            sret_cx: cross spp_cp, spie_cp, sie_cp iff(!illegal);
            tsr_cp:  coverpoint tsr;
            mode_cp: coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            tsr_cx:  cross tsr_cp, mode_cp;
        endgroup

        // B4 mstatus.FS: state x fcsr access x outcome (an fcsr access traps only with FS = Off)
        covergroup fs_cg with function sample(logic [1:0] fs, bit fcsr_acc, bit trap);   // trap = illegal-instruction exception
            fs_cp:   coverpoint fs { bins off = {0}; bins initial_ = {1}; bins clean = {2}; bins dirty = {3}; }
            use_cp:  coverpoint fcsr_acc { bins none = {0}; bins fcsr = {1}; }
            trap_cp: coverpoint trap;
            fs_cx:   cross fs_cp, use_cp, trap_cp
            {
                ignore_bins off_no_trap  = binsof(fs_cp.off) && binsof(use_cp.fcsr) && binsof(trap_cp) intersect {0};
                ignore_bins on_trap      = !binsof(fs_cp.off) && binsof(use_cp.fcsr) && binsof(trap_cp) intersect {1};
            }
        endgroup

        // FS transitions at every commit: state before / after x what the instruction did
        // (nothing, FPR write, flags only, both) x trap. Dirty is reached from every state exactly when the
        // instruction wrote an FPR or raised a flag and did not trap (Priv §3.1.6.7).
        covergroup fs_dirty_cg with function sample(logic [1:0] fs_pre, logic [1:0] fs_post, bit wr, bit flags, bit trap);
            trans_cp: coverpoint {fs_pre, fs_post}
            {
                bins off_to_dirty     = {4'b00_11};
                bins initial_to_dirty = {4'b01_11};
                bins clean_to_dirty   = {4'b10_11};
                bins dirty_stays      = {4'b11_11};
                bins off_stays        = {4'b00_00};
                bins initial_stays    = {4'b01_01};
                bins clean_stays      = {4'b10_10};
            }
            cause_cp: coverpoint {flags, wr} { bins none = {0}; bins fpr_write = {1}; bins flags_only = {2}; bins both = {3}; }
            trap_cp:  coverpoint trap;
            fs_dirty_cx: cross trans_cp, cause_cp, trap_cp
            {
                // moving to Dirty needs a cause and no trap; staying below Dirty needs no cause or a trap
                illegal_bins dirty_without_cause = (binsof(trans_cp.off_to_dirty) || binsof(trans_cp.initial_to_dirty) || binsof(trans_cp.clean_to_dirty)) &&
                                                  (binsof(cause_cp.none) || binsof(trap_cp) intersect {1});
                illegal_bins stays_with_cause    = (binsof(trans_cp.off_stays) || binsof(trans_cp.initial_stays) || binsof(trans_cp.clean_stays)) &&
                                                  !binsof(cause_cp.none) && binsof(trap_cp) intersect {0};
            }
        endgroup

        // fflags accrual at every commit: flags raised x whether fflags changed x trap.
        // The OR of a flag already set changes nothing, and a trapping instruction accrues nothing.
        covergroup fflags_cg with function sample(logic [4:0] flags, bit changed, bit trap);
            flags_cp: coverpoint flags
            {
                bins none  = {5'b00000};
                bins nx    = {5'b00001};
                bins uf    = {5'b00010};
                bins of    = {5'b00100};
                bins dz    = {5'b01000};
                bins nv    = {5'b10000};
                bins multi = {[5'b00011:5'b11111]} with (!$onehot(item));
            }
            changed_cp: coverpoint changed { bins same = {0}; bins grew = {1}; }
            trap_cp:    coverpoint trap;
            fflags_cx:  cross flags_cp, changed_cp, trap_cp
            {
                illegal_bins none_grew = binsof(flags_cp.none) && binsof(changed_cp.grew);
                illegal_bins trap_grew = binsof(trap_cp) intersect {1} && binsof(changed_cp.grew);
            }
        endgroup

        // B5.3: SFENCE.VMA and satp access in each mode with TVM clear / set (legal in M, in S iff TVM = 0, never in U)
        covergroup mmu_cg with function sample(logic [1:0] mode, bit tvm, bit sfence);
            mode_cp: coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            tvm_cp:  coverpoint tvm  { bins clear = {0}; bins set = {1}; }
            op_cp:   coverpoint sfence { bins satp = {0}; bins sfence = {1}; }
            mmu_cx:  cross mode_cp, tvm_cp, op_cp;
        endgroup

        // B5.4 satp write (committed, no trap): MODE written x flush (MODE change flushes, same MODE does not),
        // ASID value class, medeleg page-fault delegation. wmode is the MODE field of the written value
        // (RV32: bit 31 as 0 / 1); an RV64 MODE other than 0, 8, 9, 10 is unsupported and must change nothing.
        covergroup satp_cg with function sample(logic [3:0] wmode, bit asid_zero, bit asid_ones, bit flush);
            wmode_cp: coverpoint wmode
            {
                bins bare = {0};
                bins sv32 = {1} with (XL == 32);
                bins sv39 = {8} with (XL == 64);
                bins sv48 = {9} with (XL == 64);
                bins sv57 = {10} with (XL == 64);
                bins unsup_lo[] = {[1:7]} with (XL == 64);
                bins unsup_hi[] = {[11:15]} with (XL == 64);
            }
            flush_cp: coverpoint flush { bins same_mode_or_unsupported = {0}; bins mode_change = {1}; }
            asid_cp:  coverpoint {asid_ones, asid_zero} { bins zero = {2'b01}; bins ones = {2'b10}; bins other = {2'b00}; }
            wmode_x_flush: cross wmode_cp, flush_cp
            {
                // an unsupported MODE changes nothing, so it can never flush (Priv 12.1.11)
                illegal_bins unsupported_flush = binsof(flush_cp.mode_change) && (binsof(wmode_cp.unsup_lo) || binsof(wmode_cp.unsup_hi));
            }
            supported_cp: coverpoint (wmode inside {4'd0, 4'd8, 4'd9, 4'd10} || (XL == 32)) { bins unsupported = {[0:1]} with (item == 0 && XL == 64); bins supported = {1}; }
            asid_x_supported: cross asid_cp, supported_cp;
        endgroup

        // B5.4 SFENCE.VMA flush shape and its cause: rs1 value zero -> any address, rs2 ASID bits zero -> any ASID
        covergroup flush_cg with function sample(bit sfence, bit mode_change, bit any_va, bit any_asid);
            cause_cp: coverpoint {sfence, mode_change} { bins sfence = {2'b10}; bins mode_change = {2'b01}; }
            va_cp:    coverpoint any_va;
            asid_cp:  coverpoint any_asid;
            shape_cx: cross cause_cp, va_cp, asid_cp
            {
                // a MODE-change flush has no operands: both "any" outputs are 1
                illegal_bins mode_change_selective = binsof(cause_cp.mode_change) && (binsof(va_cp) intersect {0} || binsof(asid_cp) intersect {0});
            }
        endgroup

        // B5.4 medeleg: page faults 12 (fetch), 13 (load), 15 (store) delegable on both XLEN
        covergroup medeleg_cg with function sample(bit d12, bit d13, bit d15);
            d12_cp: coverpoint d12;
            d13_cp: coverpoint d13;
            d15_cp: coverpoint d15;
        endgroup

        // Sstc stimecmp access (Priv 19.1.4, 19.3): mode x menvcfg.STCE x mcounteren.TM x outcome.
        // M is always legal, U never (S-level CSR), S only with STCE = 1 and TM = 1.
        covergroup sstc_access_cg with function sample(logic [1:0] mode, bit stce, bit tm, bit legal);
            mode_cp:  coverpoint mode { bins u = {2'b00}; bins s = {2'b01}; bins m = {2'b11}; }
            stce_cp:  coverpoint stce { bins off = {0}; bins on = {1}; }
            tm_cp:    coverpoint tm   { bins off = {0}; bins on = {1}; }
            legal_cp: coverpoint legal { bins trap = {0}; bins ok = {1}; }
            access_cx: cross mode_cp, stce_cp, tm_cp, legal_cp
            {
                ignore_bins m_never_traps = binsof(mode_cp.m) && binsof(legal_cp.trap);
                ignore_bins u_never_legal = binsof(mode_cp.u) && binsof(legal_cp.ok);
                ignore_bins s_enabled_ok  = binsof(mode_cp.s) && binsof(stce_cp.on) && binsof(tm_cp.on) && binsof(legal_cp.trap);
                ignore_bins s_gated_ok    = binsof(mode_cp.s) && (binsof(stce_cp.off) || binsof(tm_cp.off)) && binsof(legal_cp.ok);
            }
        endgroup

        // Sstc mip.STIP: where the bit comes from (STCE = 0: software bit; STCE = 1: the compare) and its value
        covergroup sstc_stip_cg with function sample(bit stce, bit stip);
            stce_cp: coverpoint stce { bins software = {0}; bins compare = {1}; }
            stip_cp: coverpoint stip { bins low = {0}; bins high = {1}; }
            src_cx:  cross stce_cp, stip_cp;
        endgroup

        // Sstc committed mip write: STCE x the STIP bit written (a write under STCE = 1 must be ignored)
        covergroup sstc_mipw_cg with function sample(bit stce, bit wstip);
            stce_cp:  coverpoint stce  { bins software = {0}; bins compare = {1}; }
            wstip_cp: coverpoint wstip { bins zero = {0}; bins one = {1}; }
            mipw_cx:  cross stce_cp, wstip_cp;
        endgroup

        // Sstc compare: time against stimecmp, high word first (unsigned 64-bit, also across the RV32 halves)
        covergroup sstc_time_cg with function sample(int rel);
            rel_cp: coverpoint rel
            {
                bins hi_below       = {0};     // time[63:32] < stimecmp[63:32]
                bins hi_eq_lo_below = {1};
                bins hi_eq_lo_eq    = {2};
                bins hi_eq_lo_above = {3};
                bins hi_above       = {4};     // time[63:32] > stimecmp[63:32]
            }
        endgroup

        function new (string name = "csr_predictor", uvm_component parent = null);
            super.new(name,parent);
            sstc_access_cg = new();
            sstc_stip_cg = new();
            sstc_mipw_cg = new();
            sstc_time_cg = new();
            priv_cg = new();
            mpp_cg = new();
            s_irq_cg = new();
            s_trap_cg = new();
            sret_cg = new();
            fs_cg = new();
            mmu_cg = new();
            satp_cg = new();
            flush_cg = new();
            medeleg_cg = new();
            fs_dirty_cg = new();
            fflags_cg = new();
        endfunction:new

        csr_reg_block reg_block;
        riscv_iss     m;                // CSR state of the ISA model
        bit           wfi_wait;         // WFI retired, waiting for an interrupt line


        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(csr_reg_block)::get(this,"","REG_BLOCK",reg_block))
                `uvm_fatal(get_type_name(), "predictor could not receive register block")
            m = new();
            mirror();
        endfunction:build_phase

        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            m.reset();
            wfi_wait = 0;
            mirror();
        endtask:reset_phase

        // Copy the model's stored CSR state into the RAL mirror
        function void mirror();
            x_t v;
            foreach (m.pmpaddr[i])
                void'(reg_block.regs[csr_index_t'(pmpaddr0+i)].predict(x_t'(m.pmpaddr[i]), .kind(UVM_PREDICT_DIRECT)));
            for (int first = 0; first < PMP_ENTRIES; first += XL/8)
            begin
                for (int k = 0; k < XL/8; k++)
                    v[8*k +: 8] = m.pmpcfg[first+k];
                void'(reg_block.regs[csr_index_t'(pmpcfg0+first/4)].predict(v, .kind(UVM_PREDICT_DIRECT)));
            end
            void'(reg_block.regs[fflags].predict(x_t'(m.fflags), .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[frm].predict(x_t'(m.frm), .kind(UVM_PREDICT_DIRECT)));
            v = '0;
            v[3] = m.mstatus_mie;
            v[7] = m.mstatus_mpie;
            v[12:11] = m.mstatus_mpp;
            v[17] = m.mstatus_mprv;
            v[21] = m.mstatus_tw;
            v[1] = m.mstatus_sie;
            v[5] = m.mstatus_spie;
            v[8] = m.mstatus_spp;
            v[22] = m.mstatus_tsr;
            v[18] = m.mstatus_sum;
            v[19] = m.mstatus_mxr;
            v[20] = m.mstatus_tvm;
            v[14:13] = m.mstatus_fs;
            void'(reg_block.regs[mstatus].predict(v, .kind(UVM_PREDICT_DIRECT)));
            v = '0;
            v[1] = m.mstatus_sie;
            v[5] = m.mstatus_spie;
            v[8] = m.mstatus_spp;
            v[14:13] = m.mstatus_fs;
            v[18] = m.mstatus_sum;
            v[19] = m.mstatus_mxr;
            void'(reg_block.regs[sstatus].predict(v, .kind(UVM_PREDICT_DIRECT)));
            if(XL == 64)
                void'(reg_block.regs[satp].predict(x_t'({m.satp_mode, m.satp_asid, m.satp_ppn}), .kind(UVM_PREDICT_DIRECT)));
            else
                void'(reg_block.regs[satp].predict(x_t'({m.satp_mode == Sv32, m.satp_asid, m.satp_ppn}), .kind(UVM_PREDICT_DIRECT)));
            v = x_t'(m.menvcfg_fiom);
            if(XL == 64)
            begin
                v[XL-1] = m.menvcfg_stce;
                void'(reg_block.regs[stimecmp].predict(x_t'(m.stimecmp), .kind(UVM_PREDICT_DIRECT)));
            end
            else
            begin
                void'(reg_block.regs[menvcfgh].predict(x_t'(m.menvcfg_stce) << 31, .kind(UVM_PREDICT_DIRECT)));
                void'(reg_block.regs[stimecmp].predict(x_t'(m.stimecmp[31:0]), .kind(UVM_PREDICT_DIRECT)));
                void'(reg_block.regs[stimecmph].predict(x_t'(m.stimecmp[63:32]), .kind(UVM_PREDICT_DIRECT)));
            end
            void'(reg_block.regs[menvcfg].predict(v, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[senvcfg].predict(x_t'(m.senvcfg_fiom), .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mcounteren].predict(x_t'(m.mcounteren), .kind(UVM_PREDICT_DIRECT)));
            v = '0;
            v[3] = m.mie_msie;
            v[7] = m.mie_mtie;
            v[11] = m.mie_meie;
            v[1] = m.mie_ssie;
            v[5] = m.mie_stie;
            v[9] = m.mie_seie;
            void'(reg_block.regs[mie].predict(v, .kind(UVM_PREDICT_DIRECT)));
            v = '0;
            v[1] = m.mip_ssip;
            v[5] = m.mip_stip;
            v[9] = m.mip_seip_sw;   // software bits only
            void'(reg_block.regs[mip].predict(v, .kind(UVM_PREDICT_DIRECT)));
            v = '0;
            v[1] = m.mideleg[0];
            v[5] = m.mideleg[1];
            v[9] = m.mideleg[2];
            void'(reg_block.regs[mideleg].predict(v, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[medeleg].predict(x_t'(m.medeleg), .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[scounteren].predict(x_t'(m.scounteren), .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[stvec].predict(m.stvec, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[sscratch].predict(m.sscratch, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[sepc].predict(m.sepc, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[scause].predict(m.scause, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[stval].predict(m.stval, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mtvec].predict(m.mtvec, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mscratch].predict(m.mscratch, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mepc].predict(m.mepc, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mcause].predict(m.mcause, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[mtval].predict(m.mtval, .kind(UVM_PREDICT_DIRECT)));
            void'(reg_block.regs[minstret].predict(m.minstret[XL-1:0], .kind(UVM_PREDICT_DIRECT)));
        endfunction:mirror

        virtual function void write (csr_item t);
            csr_item exp;
            x_t rv, src, wv, base, rmw, tvec;
            logic [63:0] w64;
            logic [3:0] wr_mode;
            bit satp_wr, mode_ok, mode_change, asid_zero, asid_ones;
            bit exists, legal, illegal, irq, exc, trap_taken, mret_taken, sret_taken, to_s, wr, minstret_written, wake;
            int code, irq_code;
            logic [1:0] priv, fs_before;
            logic [4:0] ff_before;
            iss_commit_t dummy;

            if(!t.rst)
            begin
                m.reset();
                wfi_wait = 0;
                mirror();
            end

            // ── Combinational outputs from the current state ────────────────
            m.irq_ext = t.ExternalInterrupt;
            m.irq_tmr = t.TimerInterrupt;
            m.irq_sw = t.SoftwareInterrupt;
            m.irq_sext = t.SExternalInterrupt;
            m.dut_csr_rdata = '0;
            m.mtime = t.MTime;
            m.time_sync();
            priv = m.priv;
            legal = m.csr_read(t.CsrIndex, rv);             // exists and accessible in this mode
            m.priv = 2'b11;
            exists = m.csr_read(t.CsrIndex, rv);            // read mux value, whatever the mode
            m.priv = priv;
            illegal = (t.CsrAccess && !legal) || m.sys_illegal(t.mret, t.sret, t.Wfi) ||
                      (t.SfenceVma && (priv == 2'b00 || (priv == 2'b01 && m.mstatus_tvm)));
            exc  = t.ExcValid || illegal;
            code = illegal ? 2 : int'(t.ExcCause);
            irq_code = m.irq_code(t.ExternalInterrupt, t.TimerInterrupt, t.SoftwareInterrupt, t.SExternalInterrupt);
            irq  = (irq_code >= 0);
            wake = |(m.mip_value() & m.mie_value());       // mip & mie, ignores MIE and mode
            trap_taken = t.Commit && (irq || exc);
            mret_taken = t.Commit && t.mret && !trap_taken;
            sret_taken = t.Commit && t.sret && !trap_taken;
            to_s = m.trap_to_s(irq, irq ? irq_code : code);

            // Value a committed CSR instruction writes (the update below applies it)
            src = (t.CsrOperation inside {csrrwi, csrrsi, csrrci}) ? x_t'(t.Rs) : t.CsrIn;
            wr  = (t.CsrOperation inside {csrrw, csrrwi}) || (t.Rs != zero);
            rmw = rv;
            if(t.CsrIndex == mip)
                rmw[9] = m.mip_seip_sw;   // RMW base: software SEIP, not the line
            case(t.CsrOperation)
                csrrw, csrrwi: wv = src;
                csrrs, csrrsi: wv = rmw | src;
                default:       wv = rmw & ~src;
            endcase

            // satp (Priv 12.1.11): MODE is WARL, a write with an unsupported MODE changes no field; a write
            // that changes MODE flushes both TLBs (an unchanged MODE does not: ASID tags make it pointless)
            w64        = 64'(wv);
            wr_mode    = (XL == 64) ? w64[63:60] : {3'b000, w64[31]};
            mode_ok    = (XL == 64) ? (wr_mode inside {4'd0, 4'd8, 4'd9, 4'd10}) : 1'b1;
            asid_zero  = (XL == 64) ? (w64[59:44] == '0) : (w64[30:22] == '0);
            asid_ones  = (XL == 64) ? (&w64[59:44]) : (&w64[30:22]);
            satp_wr    = t.Commit && !trap_taken && t.CsrAccess && wr && (t.CsrIndex == satp);
            mode_change = satp_wr && mode_ok && (wr_mode != 4'(m.satp_mode));

            exp = csr_item::type_id::create("exp");
            exp.copy_inputs(t);
            exp.CsrOut       = rv;
            exp.chk_csrout   = exists && !(t.CsrIndex inside {mcycle, cycle, mcycleh, cycleh});   // a missing CSR traps, its read value is never used
            exp.TrapTaken    = trap_taken;
            exp.InterruptPending = irq;
            exp.TrapIsSet    = trap_taken || mret_taken || sret_taken;
            exp.RoundingMode = round_mode_t'(m.frm);
            exp.PrivMode     = priv_mode_t'(priv);
            exp.DataMode     = priv_mode_t'(m.mstatus_mprv ? m.mstatus_mpp : priv);
            exp.WfiStall     = wfi_wait && !wake;
            exp.FsOff        = (m.mstatus_fs == 2'b00);
            exp.TLBFlush     = t.Commit && !trap_taken && (t.SfenceVma || mode_change);
            exp.TLBFlushAnyVA   = !t.SfenceVma || (t.CsrIn == '0);              // rs1 value
            exp.TLBFlushAnyAsid = !t.SfenceVma || (t.SfenceAsid == '0);         // rs2 value, ASID bits
            exp.SatpMode     = m.satp_mode;
            exp.SatpAsid     = m.satp_asid;
            exp.SatpPpn      = m.satp_ppn;
            exp.MStatusSUM   = m.mstatus_sum;
            exp.MStatusMXR   = m.mstatus_mxr;
            tvec = to_s ? m.stvec : m.mtvec;
            base = {tvec[XL-1:2], 2'b00};
            exp.CsrOutPC = trap_taken ? ((irq && (tvec[1:0] == 2'b01)) ? base + x_t'(4 * irq_code) : base) :
                           sret_taken ? m.sepc : m.mepc;
            exp_port.write(exp);

            if(t.rst && t.Commit)
                priv_cg.sample(priv, t.CsrAccess, t.CsrIndex, exists, m.mcounteren, trap_taken, irq,
                               irq ? irq_code : code, t.Wfi, m.mstatus_tw,
                               (m.mie_meie && t.ExternalInterrupt) ? 1 : (m.mie_msie && t.SoftwareInterrupt) ? 2 :
                               (m.mie_mtie && t.TimerInterrupt) ? 3 : 0);

            // B4 coverage: every pending S line, the S trap entry, SRET and FS
            if(t.rst && t.Commit)
            begin
                x_t pend = m.mip_value();
                x_t ie   = m.mie_value();
                x_t dm   = m.deleg_mask();
                bit en_m = m.mstatus_mie || (priv != 2'b11);
                bit en_s = (priv == 2'b00) || ((priv == 2'b01) && m.mstatus_sie);
                foreach(S_SRC[i])
                    if(pend[S_SRC[i]])
                        s_irq_cg.sample(priv, S_SRC[i], ie[S_SRC[i]], dm[S_SRC[i]], dm[S_SRC[i]] ? en_s : en_m,
                                        trap_taken && irq && irq_code == S_SRC[i]);
                if(trap_taken && to_s && !irq)
                    s_trap_cg.sample(priv, code);
                if(t.sret)
                    sret_cg.sample(m.mstatus_spp, m.mstatus_spie, m.mstatus_sie, m.mstatus_tsr, priv, illegal);
                if(t.SfenceVma || (t.CsrAccess && t.CsrIndex == satp))
                    mmu_cg.sample(priv, m.mstatus_tvm, t.SfenceVma);
                if(exp.TLBFlush)
                    flush_cg.sample(t.SfenceVma, mode_change, exp.TLBFlushAnyVA, exp.TLBFlushAnyAsid);
                fs_cg.sample(m.mstatus_fs, t.CsrAccess && (t.CsrIndex inside {fflags, frm, fcsr}), illegal);
                // Sstc: access rules, STIP source, time against stimecmp
                if(t.CsrAccess && t.CsrIndex == stimecmp)
                    sstc_access_cg.sample(priv, m.menvcfg_stce, m.mcounteren[1], legal);
                sstc_stip_cg.sample(m.menvcfg_stce, pend[5]);
                sstc_time_cg.sample((t.MTime[63:32] < m.stimecmp[63:32]) ? 0 :
                                    (t.MTime[63:32] > m.stimecmp[63:32]) ? 4 :
                                    (t.MTime[31:0] < m.stimecmp[31:0]) ? 1 :
                                    (t.MTime[31:0] > m.stimecmp[31:0]) ? 3 : 2);
            end

            // ── State update on Commit ──────────────────────────────────────
            if(t.rst)
            begin
                minstret_written = 0;
                if(trap_taken)
                begin
                    m.pc = t.PC;
                    m.take_trap(dummy, irq, irq ? irq_code : code, (irq || illegal) ? '0 : t.Address);
                end
                else if(mret_taken)
                    m.do_mret();
                else if(sret_taken)
                    m.do_sret();
                else if(t.Commit && t.CsrAccess)
                begin
                    // Writes to the read-only space are trapped by decode, so the
                    // CSR file just ignores them (as the model's csr_write does).
                    if(wr && (t.CsrIndex[11:10] != 2'b11))
                        minstret_written = m.csr_write(t.CsrIndex, wv);
                    if(wr && (t.CsrIndex == mip) && !illegal)
                        sstc_mipw_cg.sample(m.menvcfg_stce, wv[5]);
                    if(wr && (t.CsrIndex == mstatus))
                        mpp_cg.sample(wv[12:11], m.mstatus_mpp);
                    if(wr && (t.CsrIndex == medeleg))
                        medeleg_cg.sample(m.medeleg[12], m.medeleg[13], m.medeleg[15]);
                    if(satp_wr)
                        satp_cg.sample(wr_mode, asid_zero, asid_ones, mode_change);
                end
                if(t.Commit)
                begin
                    fs_before = m.mstatus_fs;
                    ff_before = m.fflags;
                end
                if(t.Commit && !trap_taken)
                begin
                    m.fflags = m.fflags | 5'(t.FpFlags);               // Unpriv §20.2: accrued flags are ORed
                    if(t.FpRegWrite || (t.FpFlags != '0))
                        m.mstatus_fs = 2'b11;                          // Priv §3.1.6.7: FPR write or flags dirty FS
                end
                if(t.Commit)
                begin
                    fs_dirty_cg.sample(fs_before, m.mstatus_fs, t.FpRegWrite, (t.FpFlags != '0), trap_taken);
                    fflags_cg.sample(5'(t.FpFlags), (m.fflags != ff_before), trap_taken);
                end
                if(t.Commit && !trap_taken && !minstret_written)
                    m.minstret = m.minstret + 1;
                if(t.Commit && t.Wfi && !trap_taken)
                    wfi_wait = 1;
                else if(wake)
                    wfi_wait = 0;
                mirror();
            end
        endfunction:write

    endclass:csr_predictor

endpackage:csr_predictor_pkg

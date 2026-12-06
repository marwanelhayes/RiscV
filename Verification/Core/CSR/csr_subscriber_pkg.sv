// =============================================================================
// csr_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// CSR file functional coverage: one covergroup sampled on every monitored item.
//
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package csr_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import csr_item_pkg::*;
    import shared_pkg::*;

    class csr_subscriber extends uvm_subscriber #(csr_item);

        `uvm_component_utils(csr_subscriber)

        csr_item sub_item;

        // ── Functional coverage model ────────────────────────────────────────
        // rst here is active-high "operating" (item drives rst dist {0:=5,1:=400}),
        // so the CSR is exercised while rst==1. Access/operation points are gated
        // by CsrAccess as well. Bins follow the item constraints so every bin is
        // reachable (constrained-out encodings become ignore_bins).
        covergroup cvr_grp();

            // Reset / operating split.
            rst_cg: coverpoint sub_item.rst
            {
                bins idle      = {0};
                bins operating = {1};
            }

            // CSR access enable.
            CsrAccess_cg: coverpoint sub_item.CsrAccess iff(sub_item.rst)
            {
                bins no_access = {0};
                bins access    = {1};
            }

            // CSR operation - only the six R/W ops occur under access
            // (ValidCsrOperation constraint), system is excluded.
            CsrOperation_cg: coverpoint sub_item.CsrOperation iff(sub_item.rst && sub_item.CsrAccess)
            {
                bins csrrw_op  = {csrrw};
                bins csrrs_op  = {csrrs};
                bins csrrc_op  = {csrrc};
                bins csrrwi_op = {csrrwi};
                bins csrrsi_op = {csrrsi};
                bins csrrci_op = {csrrci};
                ignore_bins not_under_access = {system}; // never reachable when CsrAccess
            }

            // CSR index - every implemented CSR plus unknown addresses (illegal)
            CsrIndex_cg: coverpoint sub_item.CsrIndex iff(sub_item.rst && sub_item.CsrAccess)
            {
                bins fp_idx[]      = {fflags, frm, fcsr};
                bins status_idx[]  = {mstatus, mstatush, misa, mie, mip, medeleg, mideleg};
                bins s_idx[]       = {sstatus, sie, stvec, scounteren, senvcfg, sscratch, sepc, scause, stval, sip, satp, medelegh, stimecmp, stimecmph};
                bins trap_idx[]    = {mtvec, mscratch, mepc, mcause, mtval};
                bins counter_idx[] = {mcycle, minstret, mcycleh, minstreth, cycle, instret, cycleh, instreth, time_csr, timeh_csr};
                bins umode_idx[]   = {mcounteren, menvcfg, menvcfgh};
                bins id_idx[]      = {mvendorid, marchid, mimpid, mhartid};
                bins trig_idx[]    = {tselect, tdata1, tdata2, tdata3, tinfo};   // Sdtrig, zero triggers: read 0
                bins hpm_idx       = {[12'hB03:12'hB1F], [12'h323:12'h33F]};
                bins unknown_idx   = default;
            }

            TrapTaken_cg: coverpoint sub_item.TrapTaken iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }
            Commit_cg: coverpoint sub_item.Commit iff(sub_item.rst)       { bins no = {0}; bins yes = {1}; }

            // Code 10 remains in the unit stimulus. An invalid exception samples as -1.
            Traps_cg: coverpoint (sub_item.ExcValid ? int'(sub_item.ExcCause) : -1) iff(sub_item.rst)
            {
                bins no_trap                  = {-1};
                bins instr_addr_misaligned    = {InstrAddrMisaligned};
                bins instr_access_fault       = {InstrAccessFault};
                bins illegal_instruction      = {IllegalInstr};
                bins breakpoint               = {Breakpoint};
                bins load_addr_misaligned     = {LoadAddrMisaligned};
                bins load_access_fault        = {LoadAccessFault};
                bins store_addr_misaligned    = {StoreAddrMisaligned};
                bins store_access_fault       = {StoreAccessFault};
                bins ecall_u                  = {EcallU};
                bins ecall_s                  = {EcallS};
                bins ecall_h                  = {10};
                bins ecall_m                  = {EcallM};
                bins instr_page_fault         = {InstrPageFault};
                bins load_page_fault          = {LoadPageFault};
                bins store_page_fault         = {StorePageFault};
            }

            // Machine return.
            mret_cg: coverpoint sub_item.mret iff(sub_item.rst)
            {
                bins no_mret = {0};
                bins mret    = {1};
            }

            // Supervisor return, FP instruction and S external line
            sret_cg: coverpoint sub_item.sret iff(sub_item.rst)            { bins no = {0}; bins yes = {1}; }
            // FP instruction in M: FPR write, raised flags (each flag alone, several, none) and mstatus.FS = Off
            FpRegWrite_cg: coverpoint sub_item.FpRegWrite iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }
            FpFlags_cg: coverpoint sub_item.FpFlags iff(sub_item.rst)
            {
                bins none  = {5'b00000};
                bins nx    = {5'b00001};
                bins uf    = {5'b00010};
                bins of    = {5'b00100};
                bins dz    = {5'b01000};
                bins nv    = {5'b10000};
                bins multi = {[5'b00011:5'b11111]} with (!$onehot(item));
            }
            FsOff_cg: coverpoint sub_item.FsOff iff(sub_item.rst)          { bins fs_on = {0}; bins fs_off = {1}; }
            SExternalInterrupt_cg: coverpoint sub_item.SExternalInterrupt iff(sub_item.rst) { bins low = {0}; bins high = {1}; }

            // WFI, privilege mode and the WFI hold (mode crosses are in the predictor)
            Wfi_cg:      coverpoint sub_item.Wfi iff(sub_item.rst)      { bins no = {0}; bins yes = {1}; }
            PrivMode_cg: coverpoint sub_item.PrivMode iff(sub_item.rst) { bins u = {UserMode}; bins s = {SupervisorMode}; bins m = {MachineMode}; }
            WfiStall_cg: coverpoint sub_item.WfiStall iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }

            // SFENCE.VMA, the TLB flush, satp / SUM / MXR outputs and the MPRV-effective mode
            SfenceVma_cg: coverpoint sub_item.SfenceVma iff(sub_item.rst)   { bins no = {0}; bins yes = {1}; }
            TLBFlush_cg:  coverpoint sub_item.TLBFlush iff(sub_item.rst)    { bins no = {0}; bins yes = {1}; }
            TLBFlushAnyVA_cg:   coverpoint sub_item.TLBFlushAnyVA iff(sub_item.rst)   { bins no = {0}; bins yes = {1}; }
            TLBFlushAnyAsid_cg: coverpoint sub_item.TLBFlushAnyAsid iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }
            // Sv32 on RV32; Sv39 / Sv48 / Sv57 on RV64 (the MODE is WARL, other values never reach the output)
            SatpMode_cg:  coverpoint 4'(sub_item.SatpMode) iff(sub_item.rst)
            {
                bins bare = {0};
                bins sv32 = {[0:15]} with (item == 1 && FINAL_DATA_WIDTH == 32);
                bins sv39 = {[0:15]} with (item == 8 && FINAL_DATA_WIDTH == 64);
                bins sv48 = {[0:15]} with (item == 9 && FINAL_DATA_WIDTH == 64);
                bins sv57 = {[0:15]} with (item == 10 && FINAL_DATA_WIDTH == 64);
            }
            // ASID read back: zero, all ones, anything else
            SatpAsid_cg:  coverpoint sub_item.SatpAsid iff(sub_item.rst)
            {
                bins zero = {0};
                bins ones = {'1};
                bins other = default;
            }
            MStatusSUM_cg: coverpoint sub_item.MStatusSUM iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }
            MStatusMXR_cg: coverpoint sub_item.MStatusMXR iff(sub_item.rst) { bins no = {0}; bins yes = {1}; }
            DataMode_cg:  coverpoint sub_item.DataMode iff(sub_item.rst)    { bins u = {UserMode}; bins s = {SupervisorMode}; bins m = {MachineMode}; }

            // Interrupt request lines.
            TimerInterrupt_cg: coverpoint sub_item.TimerInterrupt iff(sub_item.rst)
            {
                bins low  = {0};
                bins high = {1};
            }
            ExternalInterrupt_cg: coverpoint sub_item.ExternalInterrupt iff(sub_item.rst)
            {
                bins low  = {0};
                bins high = {1};
            }
            SoftwareInterrupt_cg: coverpoint sub_item.SoftwareInterrupt iff(sub_item.rst)
            {
                bins low  = {0};
                bins high = {1};
            }

            // Trap-taken output.
            TrapIsSet_cg: coverpoint sub_item.TrapIsSet iff(sub_item.rst)
            {
                bins clear = {0};
                bins set   = {1};
            }

            // Rounding mode output (driven by frm / fcsr writes).
            RoundingMode_cg: coverpoint sub_item.RoundingMode iff(sub_item.rst)
            {
                bins rne = {RNE};
                bins rtz = {RTZ};
                bins rdn = {RDN};
                bins rup = {RUP};
                bins rmm = {RMM};
                bins dyn = {DYN};
            }

            // ── Crosses ──────────────────────────────────────────────────────
            // Each writable CSR exercised with each R/W operation.
            CsrOp_x_CsrIndex_cx: cross CsrOperation_cg, CsrIndex_cg;

            // Trap cause vs machine-return. mret is forced low whenever a trap is
            // present (DirectedTraffic), so only no_trap pairs with mret==1.
            Traps_x_mret_cx: cross Traps_cg, mret_cg
            {
                ignore_bins trap_with_mret = binsof(mret_cg.mret) && (!binsof(Traps_cg.no_trap));
            }

            // Interrupt lines vs the resulting trap-taken flag.
            Timer_x_Trap_cx:    cross TimerInterrupt_cg,    TrapIsSet_cg;
            External_x_Trap_cx: cross ExternalInterrupt_cg, TrapIsSet_cg;
            Software_x_Trap_cx: cross SoftwareInterrupt_cg, TrapIsSet_cg;
            SExternal_x_Trap_cx: cross SExternalInterrupt_cg, TrapIsSet_cg;
            // SRET in each mode
            sret_x_mode_cx: cross sret_cg, PrivMode_cg;
            // Flush and its shape: every (flush, any-VA, any-ASID) combination (a trapped SFENCE.VMA does not flush)
            Flush_x_Any_cx: cross TLBFlush_cg, TLBFlushAnyVA_cg, TLBFlushAnyAsid_cg;

        endgroup:cvr_grp

        function new (string name = "csr_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:csr_subscriber

endpackage: csr_subscriber_pkg

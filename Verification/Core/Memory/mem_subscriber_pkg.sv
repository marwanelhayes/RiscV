// =============================================================================
// mem_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// Memory stage functional coverage: one covergroup sampled on every monitored item.
//
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package mem_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mem_item_pkg::*;
    import shared_pkg::*;

    class mem_subscriber extends uvm_subscriber #(mem_item);

        `uvm_component_utils(mem_subscriber)


        mem_item sub_item;

        localparam int MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;      // Sv57 leaf / Sv32 megapage

        int ml_bins [];        // {SatpMode, level} pairs a translated hit can have
        int va_bins [];        // {SatpMode, store, VAFault} pairs reachable at this XLEN


        // ── Functional coverage model ────────────────────────────────────────
        // Samples while out of reset. Covers the cache-hit response, access
        // controls, selectors, FP status pass-through and the data busses
        // (sign partition), plus every load/store size on every legal lane.
        covergroup cvr_grp();

            // Access size and byte lane of the serviced (MEM advancing) access.
            // LWU/LD/SD exist only on RV64; misaligned lanes are excluded
            // because trapping accesses are suppressed at M.
            LoadSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.MemReadM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins lb = {B};
                bins lh = {HW};
                bins lw = {W};
                bins lbu = {BU};
                bins lhu = {HWU};
                bins lwu = {WU} with (FINAL_DATA_WIDTH == 64);
                bins ld  = {D}  with (FINAL_DATA_WIDTH == 64);
            }
            StoreSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.MemWriteM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins sb = {B};
                bins sh = {HW};
                bins sw = {W};
                bins sd = {D} with (FINAL_DATA_WIDTH == 64);
            }
            Lane_cg: coverpoint sub_item.ALUOutM[$clog2(FINAL_DATA_WIDTH/8)-1:0] iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins lane[] = {[0:(FINAL_DATA_WIDTH/8)-1]};
            }

            // A extension operation of the serviced access, .W and .D (RV64)
            AmoOp_cg: coverpoint sub_item.AmoOpM iff(sub_item.rst && sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM);
            AmoSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins w = {W};
                bins d = {D} with (FINAL_DATA_WIDTH == 64);
            }

            ValidM_cg: coverpoint sub_item.ValidM iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            MemReadM_cg: coverpoint sub_item.MemReadM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            StallW_cg: coverpoint sub_item.StallW iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }

            TrapPendingM_cg: coverpoint sub_item.TrapPendingM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            FlushW_cg: coverpoint sub_item.FlushW iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }

            // Cache response.
            CacheHitM_cg: coverpoint sub_item.CacheHitM iff(sub_item.rst)
            {
                bins miss = {0};
                bins hit  = {1};
            }

            // Access / write-back controls.
            MemWriteM_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            RegWriteM_cg: coverpoint sub_item.RegWriteM iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            FPURegWriteM_cg: coverpoint sub_item.FPURegWriteM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            RegWriteW_cg: coverpoint sub_item.RegWriteW iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }

            SelectorM_cg: coverpoint sub_item.SelectorM iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            SelectorW_cg: coverpoint sub_item.SelectorW iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            MoveOperationM_cg: coverpoint sub_item.MoveOperationM iff(sub_item.rst)
            {
                bins fpu_to_reg = {FPUToReg};
                bins reg_to_fpu = {RegToFPU};
                bins fpu_to_fpu = {FPUToFPU};
            }

            // FP status flags carried through MEM.
            OverflowM_cg: coverpoint sub_item.OverflowM iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            UnderflowM_cg: coverpoint sub_item.UnderflowM iff(sub_item.rst)   { bins lo = {0}; bins hi = {1}; }
            NaNM_cg: coverpoint sub_item.NaNM iff(sub_item.rst)               { bins lo = {0}; bins hi = {1}; }
            InfM_cg: coverpoint sub_item.InfM iff(sub_item.rst)               { bins lo = {0}; bins hi = {1}; }
            ZeroM_cg: coverpoint sub_item.ZeroM iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }
            InvalidDivM_cg: coverpoint sub_item.InvalidDivM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            // Destination registers (RdM not zero when RegWriteM).
            RdM_cg: coverpoint sub_item.RdM iff(sub_item.rst)
            {
                ignore_bins x0 = {zero};
            }

            // Data busses - sign partition.
            ALUOutM_cg: coverpoint sub_item.ALUOutM[$bits(sub_item.ALUOutM)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            ReadDataW_cg: coverpoint sub_item.ReadDataW[$bits(sub_item.ReadDataW)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }
            ALUOutW_cg: coverpoint sub_item.ALUOutW[$bits(sub_item.ALUOutW)-1] iff(sub_item.rst)
            {
                bins negative = {1};   // sign bit, any XLEN
                bins positive = {0};
            }

            // ── Translation: Sv32 on RV32, Sv39 / Sv48 / Sv57 on RV64 ───────
            // Mode and privilege of a serviced access
            Mode_cg: coverpoint sub_item.SatpMode
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM)
            {
                bins bare = {Bare};
                bins sv32 = {Sv32} with (FINAL_DATA_WIDTH == 32);
                bins sv39 = {Sv39} with (FINAL_DATA_WIDTH == 64);
                bins sv48 = {Sv48} with (FINAL_DATA_WIDTH == 64);
                bins sv57 = {Sv57} with (FINAL_DATA_WIDTH == 64);
            }
            Priv_cg: coverpoint sub_item.DataMode
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM)
            {
                bins user       = {UserMode};
                bins supervisor = {SupervisorMode};
                bins machine    = {MachineMode};
            }
            Mode_x_Priv_cx: cross Mode_cg, Priv_cg;
            // Fault of a serviced access
            DataExc_cg: coverpoint sub_item.DataExcCauseM iff(sub_item.rst && !sub_item.StallW && sub_item.DataExcM)
            {
                bins load_access  = {LoadAccessFault};
                bins store_access = {StoreAccessFault};
                bins load_page    = {LoadPageFault};
                bins store_page   = {StorePageFault};
            }
            PTWBusy_cg: coverpoint sub_item.PTWBusy iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            ITLBWaitF_cg: coverpoint sub_item.ITLBWaitF iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            // SFENCE.VMA kind = {rs1 value == 0, rs2 value == 0}: all, ASID, VA, VA + ASID
            FlushKind_cg: coverpoint {sub_item.TLBFlushAnyVA, sub_item.TLBFlushAnyAsid} iff(sub_item.rst && sub_item.TLBFlush)
            {
                bins all     = {2'b11};
                bins asid    = {2'b10};
                bins va      = {2'b01};
                bins va_asid = {2'b00};
            }
            // Walker answer to the ITLB: none, refill, new page / access fault
            IWalk_cg: coverpoint {sub_item.RefillI, sub_item.FaultI, sub_item.FaultAccI} iff(sub_item.rst)
            {
                bins none   = {3'b000};
                bins refill = {3'b100};
                bins pfault = {3'b010};
                bins afault = {3'b011};
            }
            RefillLevel_cg: coverpoint sub_item.RefillLevel iff(sub_item.rst && sub_item.RefillI)
            {
                bins lvl[] = {[0:MAX_LEVEL]};
            }
            RefillG_cg: coverpoint sub_item.RefillFlags[6] iff(sub_item.rst && sub_item.RefillI)
            {
                bins non_g = {0};
                bins g     = {1};
            }
            // Translated DTLB hit of a serviced access: {mode, entry page level}, the levels the mode has
            HitModeLevel_cg: coverpoint {sub_item.SatpMode, sub_item.HitLevel}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode && sub_item.SatpMode != Bare && sub_item.DTLBHit)
            {
                bins pair[] = ml_bins;
            }
            // VAFault per mode x access type: {mode, store, VAFault} reachable at this XLEN (constant 0 on RV32)
            VaFault_cg: coverpoint {sub_item.SatpMode, sub_item.MemWriteM, sub_item.DTLBVAFault}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode)
            {
                bins pair[] = va_bins;
            }
            // ASID / G class of the hit (or of the VPN-only match that missed)
            // (a VPN-only match under another ASID is a miss: the walk stalls, so StallW is not required)
            HitClass_cg: coverpoint sub_item.HitClass
                iff(sub_item.rst && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode && sub_item.SatpMode != Bare)
            {
                bins g_other_asid  = {3'd1};
                bins g_same_asid   = {3'd2};
                bins asid_match    = {3'd3};
                bins asid_mismatch = {3'd4};
            }
            // A PTE read against PMP entry 0: {NA4 region, R, denied}. An NA4 region with R on one
            // PTE word passes a 4-byte read but an 8-byte read straddles it (RV64)
            PtePmp_cg: coverpoint {sub_item.PmpCfg[0][4:3] == 2'b10, sub_item.PmpCfg[0][0], sub_item.PtePmpFault} iff(sub_item.rst && sub_item.PTWBusy)
            {
                bins pass          = {3'b000, 3'b010, 3'b100, 3'b110};
                bins region_deny   = {3'b001, 3'b011};
                bins na4_noperm    = {3'b101};
                bins na4_straddle  = {3'b111} with (FINAL_DATA_WIDTH == 64);
            }

            // ── I/O window (uncached path, PMA) ──────────────────────────────
            // A serviced access that went through the uncached port: load / store x size
            IoKind_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst && sub_item.UncachedM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins load  = {0};
                bins store = {1};
            }
            IoSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.UncachedM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins b   = {B};
                bins hw  = {HW};
                bins w   = {W};
                bins bu  = {BU};
                bins hwu = {HWU};
                bins wu  = {WU} with (FINAL_DATA_WIDTH == 64);
                bins d   = {D}  with (FINAL_DATA_WIDTH == 64);
            }
            // The access is frozen by StallW once its Done is up: no second beat (memory_sva a_uc_done_held)
            IoFreeze_cg: coverpoint sub_item.StallW iff(sub_item.rst && sub_item.UncachedM && sub_item.UcDone)
            {
                bins advance = {0};
                bins frozen  = {1};
            }
            // AMO / LR / SC into I/O: access fault (LR: load, SC / AMO*: store)
            IoAmoOp_cg: coverpoint sub_item.AmoOpM iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM && sub_item.AmoM && sub_item.IoM && sub_item.DataExcM)
            {
                bins lr  = {AMO_LR};
                bins sc  = {AMO_SC};
                bins rmw = {AMO_SWAP, AMO_ADD, AMO_XOR, AMO_AND, AMO_OR, AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU};
            }
            IoAmoCause_cg: coverpoint sub_item.DataExcCauseM iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM && sub_item.AmoM && sub_item.IoM && sub_item.DataExcM)
            {
                bins load_access  = {LoadAccessFault};
                bins store_access = {StoreAccessFault};
            }

            // ── Crosses ──────────────────────────────────────────────────────
            MemWrite_x_CacheHit_cx: cross MemWriteM_cg, CacheHitM_cg;
            Selector_x_RegWrite_cx: cross SelectorM_cg, RegWriteM_cg;
            MemRead_x_CacheHit_cx:  cross MemReadM_cg, CacheHitM_cg;
            LoadLane_cx:  cross LoadSize_cg, Lane_cg
            {
                ignore_bins half = binsof(LoadSize_cg) intersect {HW, HWU} && binsof(Lane_cg) intersect {1, 3, 5, 7};
                ignore_bins word = binsof(LoadSize_cg) intersect {W, WU}   && binsof(Lane_cg) intersect {[1:3], [5:7]};
                ignore_bins dbl  = binsof(LoadSize_cg) intersect {D}       && binsof(Lane_cg) intersect {[1:7]};
            }
            IoAccess_cx: cross IoKind_cg, IoSize_cg
            {
                ignore_bins store_unsigned = binsof(IoKind_cg.store) && binsof(IoSize_cg) intersect {BU, HWU, WU};
            }
            IoAmo_cx: cross IoAmoOp_cg, IoAmoCause_cg
            {
                ignore_bins lr_store = binsof(IoAmoOp_cg.lr) && binsof(IoAmoCause_cg.store_access);
                ignore_bins lr_load  = !binsof(IoAmoOp_cg.lr) && binsof(IoAmoCause_cg.load_access);
            }
            StoreLane_cx: cross StoreSize_cg, Lane_cg
            {
                ignore_bins half = binsof(StoreSize_cg) intersect {HW} && binsof(Lane_cg) intersect {1, 3, 5, 7};
                ignore_bins word = binsof(StoreSize_cg) intersect {W}  && binsof(Lane_cg) intersect {[1:3], [5:7]};
                ignore_bins dbl  = binsof(StoreSize_cg) intersect {D}  && binsof(Lane_cg) intersect {[1:7]};
            }

        endgroup:cvr_grp

        // One {mode, level} bin per page level the mode has (level 0 = 4 KiB)
        function void add_levels (vm_mode_t mode);
            for (int l = 0; l < vm_levels(mode); l++)
            begin
                ml_bins = new[ml_bins.size() + 1](ml_bins);
                ml_bins[ml_bins.size() - 1] = int'({mode, 3'(l)});
            end
        endfunction:add_levels

        // {mode, store, VAFault}: VAFault only exists on RV64 in a translating mode
        function void add_va (vm_mode_t mode, bit can_fault);
            for (int st = 0; st < 2; st++)
                for (int vf = 0; vf <= int'(can_fault); vf++)
                begin
                    va_bins = new[va_bins.size() + 1](va_bins);
                    va_bins[va_bins.size() - 1] = int'({mode, 1'(st), 1'(vf)});
                end
        endfunction:add_va

        function new (string name = "mem_subscriber", uvm_component parent = null);
            super.new(name,parent);
            add_va(Bare, 0);
            if (FINAL_DATA_WIDTH == 64)
            begin
                add_levels(Sv39);
                add_levels(Sv48);
                add_levels(Sv57);
                add_va(Sv39, 1);
                add_va(Sv48, 1);
                add_va(Sv57, 1);
            end
            else
            begin
                add_levels(Sv32);
                add_va(Sv32, 0);
            end
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:mem_subscriber

endpackage: mem_subscriber_pkg

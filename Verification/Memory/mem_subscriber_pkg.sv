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

            // ── Sv32 (RV32 only: the RV64 bins are removed) ─────────────────
            // Translation mode of a serviced access: {satp.MODE, DataMode}
            Xlate_cg: coverpoint {sub_item.SatpMode, sub_item.DataMode}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM)
            {
                bins bare[] = {3'b000, 3'b001, 3'b011};
                bins sv32[] = {3'b100, 3'b101, 3'b111} with (FINAL_DATA_WIDTH == 32);
            }
            // Fault of a serviced access (PMP/RAM access faults on both widths)
            DataExc_cg: coverpoint sub_item.DataExcCauseM iff(sub_item.rst && !sub_item.StallW && sub_item.DataExcM)
            {
                bins load_access  = {LoadAccessFault};
                bins store_access = {StoreAccessFault};
                bins load_page    = {LoadPageFault} with (FINAL_DATA_WIDTH == 32);
                bins store_page   = {StorePageFault} with (FINAL_DATA_WIDTH == 32);
            }
            PTWBusy_cg: coverpoint sub_item.PTWBusy iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1} with (FINAL_DATA_WIDTH == 32);
            }
            ITLBWaitF_cg: coverpoint sub_item.ITLBWaitF iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1} with (FINAL_DATA_WIDTH == 32);
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1} with (FINAL_DATA_WIDTH == 32);
            }
            // Walker answer to the ITLB: none, 4 KiB / 4 MiB refill, new page / access fault
            IWalk_cg: coverpoint {sub_item.RefillI, sub_item.RefillMega, sub_item.FaultI, sub_item.FaultAccI} iff(sub_item.rst)
            {
                bins none   = {4'b0000, 4'b0100};
                bins page   = {4'b1000} with (FINAL_DATA_WIDTH == 32);
                bins mega   = {4'b1100} with (FINAL_DATA_WIDTH == 32);
                bins pfault = {4'b0010, 4'b0110} with (FINAL_DATA_WIDTH == 32);
                bins afault = {4'b0011, 4'b0111} with (FINAL_DATA_WIDTH == 32);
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
            StoreLane_cx: cross StoreSize_cg, Lane_cg
            {
                ignore_bins half = binsof(StoreSize_cg) intersect {HW} && binsof(Lane_cg) intersect {1, 3, 5, 7};
                ignore_bins word = binsof(StoreSize_cg) intersect {W}  && binsof(Lane_cg) intersect {[1:3], [5:7]};
                ignore_bins dbl  = binsof(StoreSize_cg) intersect {D}  && binsof(Lane_cg) intersect {[1:7]};
            }

        endgroup:cvr_grp

        function new (string name = "mem_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:mem_subscriber

endpackage: mem_subscriber_pkg

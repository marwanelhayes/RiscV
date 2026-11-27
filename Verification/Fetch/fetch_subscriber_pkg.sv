// =============================================================================
// fetch_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// Fetch stage subscriber package for UVM verification.
// =============================================================================
package fetch_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import fetch_item_pkg::*;
    import shared_pkg::*;

    class fetch_subscriber extends uvm_subscriber #(fetch_item);

        `uvm_component_utils(fetch_subscriber)


        fetch_item sub_item;

        // ── Functional coverage model ────────────────────────────────────────
        // Covers reset, the stall/flush controls and the cache-hit response.
        // PCF is word aligned (ProgramCounter constraint) so only the aligned
        // bin is meaningful.
        covergroup cvr_grp();

            rst_cg: coverpoint sub_item.rst
            {
                bins active = {0};
                bins idle   = {1};
            }

            StallD_cg: coverpoint sub_item.StallD iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            FlushD_cg: coverpoint sub_item.FlushD iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            StallBit_cg: coverpoint sub_item.StallBit iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            FlushBit_cg: coverpoint sub_item.FlushBit iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            CacheHitF_cg: coverpoint sub_item.CacheHitF iff(sub_item.rst)
            {
                bins miss = {0};
                bins hit  = {1};
            }

            // PC alignment (always word aligned by constraint).
            PCF_align_cg: coverpoint sub_item.PCF[1:0] iff(sub_item.rst)
            {
                bins aligned = {2'b00};
            }

            // ── Sv32 (RV32 only: the RV64 bins are removed) ─────────────────
            // Translation mode of an advancing fetch: {satp.MODE, PrivMode}
            Xlate_cg: coverpoint {sub_item.SatpMode, sub_item.PrivMode} iff(sub_item.rst && !sub_item.StallD)
            {
                bins bare[] = {3'b000, 3'b001, 3'b011};
                bins sv32[] = {3'b100, 3'b101, 3'b111} with (FINAL_DATA_WIDTH == 32);
            }
            ITLBMissF_cg: coverpoint sub_item.ITLBMissF iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1} with (FINAL_DATA_WIDTH == 32);
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1} with (FINAL_DATA_WIDTH == 32);
            }
            // Walker answer: none, 4 KiB / 4 MiB refill, page / access walk fault
            Walk_cg: coverpoint {sub_item.RefillI, sub_item.RefillMega, sub_item.FaultI, sub_item.FaultAccI} iff(sub_item.rst)
            {
                bins none   = {4'b0000, 4'b0100};
                bins page   = {4'b1000} with (FINAL_DATA_WIDTH == 32);
                bins mega   = {4'b1100} with (FINAL_DATA_WIDTH == 32);
                bins pfault = {4'b0010, 4'b0110} with (FINAL_DATA_WIDTH == 32);
                bins afault = {4'b0011, 4'b0111} with (FINAL_DATA_WIDTH == 32);
            }
            // Cause of a fetch fault held in IF/ID
            FetchExc_cg: coverpoint sub_item.FetchExcCauseD iff(sub_item.rst && sub_item.ValidD && sub_item.FetchExcD)
            {
                bins access = {InstrAccessFault};
                bins page   = {InstrPageFault} with (FINAL_DATA_WIDTH == 32);
            }

            // ── Crosses ──────────────────────────────────────────────────────
            // A redirect is only raised when EX advances, and a stall or a
            // miss stops EX, so FlushD never meets StallD or a miss (fetch_top
            // enforces FlushD = FlushBit & !StallD to match the contract).
            Stall_x_Flush_cx:    cross StallD_cg, FlushD_cg
            {
                ignore_bins flush_while_stalled = binsof(StallD_cg.hi) && binsof(FlushD_cg.hi);
            }
            CacheHit_x_Flush_cx: cross CacheHitF_cg, FlushD_cg
            {
                ignore_bins flush_on_miss = binsof(CacheHitF_cg.miss) && binsof(FlushD_cg.hi);
            }
            StallBit_x_FlushBit_cx: cross StallBit_cg, FlushBit_cg;

        endgroup:cvr_grp

        function new (string name = "fetch_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:fetch_subscriber

endpackage: fetch_subscriber_pkg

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

        localparam int ITLB_MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;     // Sv57 leaf / Sv32 megapage

        int ml_bins [];         // {SatpMode, level} pairs a translated hit can have
        int va_bins [];        // {SatpMode, VAFault} pairs reachable at this XLEN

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

            // ── Translation: Sv32 on RV32, Sv39 / Sv48 / Sv57 on RV64 ───────
            // Mode of an advancing fetch x privilege (machine mode is never translated)
            Mode_cg: coverpoint sub_item.SatpMode iff(sub_item.rst && !sub_item.StallD)
            {
                bins bare = {Bare};
                bins sv32 = {Sv32} with (FINAL_DATA_WIDTH == 32);
                bins sv39 = {Sv39} with (FINAL_DATA_WIDTH == 64);
                bins sv48 = {Sv48} with (FINAL_DATA_WIDTH == 64);
                bins sv57 = {Sv57} with (FINAL_DATA_WIDTH == 64);
            }
            Priv_cg: coverpoint sub_item.PrivMode iff(sub_item.rst && !sub_item.StallD)
            {
                bins user       = {UserMode};
                bins supervisor = {SupervisorMode};
                bins machine    = {MachineMode};
            }
            Mode_x_Priv_cx: cross Mode_cg, Priv_cg;
            ITLBMissF_cg: coverpoint sub_item.ITLBMissF iff(sub_item.rst)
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
            // Walker answer: none, refill, page / access walk fault
            Walk_cg: coverpoint {sub_item.RefillI, sub_item.FaultI, sub_item.FaultAccI} iff(sub_item.rst)
            {
                bins none   = {3'b000};
                bins refill = {3'b100};
                bins pfault = {3'b010};
                bins afault = {3'b011};
            }
            RefillLevel_cg: coverpoint sub_item.RefillLevel iff(sub_item.rst && sub_item.RefillI)
            {
                bins lvl[] = {[0:ITLB_MAX_LEVEL]};
            }
            RefillG_cg: coverpoint sub_item.RefillFlags[6] iff(sub_item.rst && sub_item.RefillI)
            {
                bins non_g = {0};
                bins g     = {1};
            }
            // Translated hit: {mode, entry page level}, the levels the mode has
            HitModeLevel_cg: coverpoint {sub_item.SatpMode, sub_item.HitLevel}
                iff(sub_item.rst && sub_item.ITLBHit && sub_item.SatpMode != Bare && sub_item.PrivMode != MachineMode)
            {
                bins pair[] = ml_bins;
            }
            // VAFault per mode: {mode, VAFault} pairs reachable at this XLEN (constant 0 on RV32)
            VaFault_cg: coverpoint {sub_item.SatpMode, sub_item.ITLBVAFault} iff(sub_item.rst)
            {
                bins pair[] = va_bins;
            }
            // ASID / G class of the hit (or of the VPN-only match that missed)
            HitClass_cg: coverpoint sub_item.HitClass iff(sub_item.rst && sub_item.SatpMode != Bare && sub_item.PrivMode != MachineMode)
            {
                bins g_other_asid  = {3'd1};
                bins g_same_asid   = {3'd2};
                bins asid_match    = {3'd3};
                bins asid_mismatch = {3'd4};
            }
            // Cause of a fetch fault held in IF/ID
            FetchExc_cg: coverpoint sub_item.FetchExcCauseD iff(sub_item.rst && sub_item.ValidD && sub_item.FetchExcD)
            {
                bins access = {InstrAccessFault};
                bins page   = {InstrPageFault};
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

        // One {mode, level} bin per page level the mode has (level 0 = 4 KiB)
        function void add_levels (vm_mode_t mode);
            for (int l = 0; l < vm_levels(mode); l++)
            begin
                ml_bins = new[ml_bins.size() + 1](ml_bins);
                ml_bins[ml_bins.size() - 1] = int'({mode, 3'(l)});
            end
        endfunction:add_levels

        function new (string name = "fetch_subscriber", uvm_component parent = null);
            super.new(name,parent);
            if (FINAL_DATA_WIDTH == 64)
            begin
                va_bins = '{int'({Bare, 1'b0}), int'({Sv39, 1'b0}), int'({Sv39, 1'b1}), int'({Sv48, 1'b0}), int'({Sv48, 1'b1}), int'({Sv57, 1'b0}), int'({Sv57, 1'b1})};
                add_levels(Sv39);
                add_levels(Sv48);
                add_levels(Sv57);
            end
            else
            begin
                va_bins = '{int'({Bare, 1'b0}), int'({Sv32, 1'b0})};
                add_levels(Sv32);
            end
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:fetch_subscriber

endpackage: fetch_subscriber_pkg

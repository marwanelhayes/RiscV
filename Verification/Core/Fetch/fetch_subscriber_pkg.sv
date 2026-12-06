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
    import fetch_code_pkg::*;

    typedef enum int {A_NONE, A_HIT, A_MISS} access_t;      // straddle access: none, completion at PC + 2 (buffer hit), first access after a redirect (split fill)
    typedef enum int {X_WORD, X_LINE, X_PAGE} crossing_t;   // what the second half of a straddle starts: a grain, a cache line, a page

    class fetch_subscriber extends uvm_subscriber #(fetch_item);

        `uvm_component_utils(fetch_subscriber)


        fetch_item sub_item;

        localparam int ITLB_MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;     // Sv57 leaf / Sv32 megapage

        access_t   access;      // straddle access of this sample
        crossing_t crossing;    // boundary crossed by a straddle at PCF
        bit        compressed;  // the instruction at PCF is 16 bits long (next sequential PC = PC + 2)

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

            // PC alignment: parcel aligned (Unpriv §27.1), bit 0 is never set by the stimulus.
            PCF_align_cg: coverpoint sub_item.PCF[1:0] iff(sub_item.rst)
            {
                bins word_aligned = {2'b00};
                bins halfword     = {2'b10};
            }

            // ── Parcels and the parcel buffer ──────────────────────────────
            // Straddle (32-bit instruction at PCF[1] = 1) x {hit: completion at PC + 2, miss: first
            // access after a redirect} x {word, line, page} crossing (fetch_code_pkg places straddles
            // at every page boundary and at line boundaries around the first page boundary)
            Access_cg: coverpoint access iff(sub_item.rst && access != A_NONE)
            {
                bins hit  = {A_HIT};
                bins miss = {A_MISS};
            }
            Crossing_cg: coverpoint crossing iff(sub_item.rst && access != A_NONE)
            {
                bins word = {X_WORD};
                bins line = {X_LINE};
                bins page = {X_PAGE};
            }
            Straddle_cx: cross Access_cg, Crossing_cg;
            // Buffer-hit access (PC + 2) with an ITLB miss: the next page of a page-crossing straddle is not in the ITLB
            HitItlbMiss_cg: coverpoint sub_item.ITLBMissF iff(sub_item.rst && access == A_HIT)
            {
                bins walk   = {1};
                bins mapped = {0};
            }
            // Fault on the PC + 2 access (Priv §3.1.16: tval = PC + 2), by cause
            HiFault_cg: coverpoint sub_item.FetchExcCauseD iff(sub_item.rst && sub_item.ValidD && sub_item.FetchExcD && sub_item.FetchExcHiD)
            {
                bins access = {InstrAccessFault};
                bins page   = {InstrPageFault};
            }
            // Redirect while the straddle completion is pending (the buffered parcel is dropped)
            HitRedirect_cg: coverpoint sub_item.FlushD iff(sub_item.rst && access == A_HIT)
            {
                bins redirect = {1};
                bins none     = {0};
            }
            // Length x quadrant (parcel bits [1:0]) of the instruction at PCF; 11 is a 32-bit instruction
            Quadrant_cg: coverpoint {compressed, sub_item.ParcelF[1:0]} iff(sub_item.rst && sub_item.CacheHitRawF && access != A_HIT)
            {
                bins c_q0  = {3'b100};
                bins c_q1  = {3'b101};
                bins c_q2  = {3'b110};
                bins full  = {3'b011};
            }
            // Reserved / illegal 16-bit encodings expand to 0 (Unpriv §27.8); legal ones to a non-zero instruction
            Illegal_cg: coverpoint {sub_item.IsCompressedD, sub_item.InstructionD == 32'h0} iff(sub_item.rst && sub_item.ValidD && !sub_item.FetchExcD)
            {
                bins c_illegal = {2'b11};
                bins c_legal   = {2'b10};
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
            access = A_NONE;
            if (t.FetchVAddrF != t.PCF)
                access = A_HIT;
            else if (t.PCF[1] && (t.CacheHitRawF === 1'b1) && !t.CacheHitF)
                access = A_MISS;
            crossing = X_WORD;
            if (((t.PCF + 2) % PAGE_BYTES) == 0)
                crossing = X_PAGE;
            else if (((t.PCF + 2) % LINE_BYTES) == 0)
                crossing = X_LINE;
            compressed = (t.PCPlus4F - t.PCF == 2);
            cvr_grp.sample();
        endfunction

    endclass:fetch_subscriber

endpackage: fetch_subscriber_pkg

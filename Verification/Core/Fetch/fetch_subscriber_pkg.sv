// Used by fetch_env_pkg.
package fetch_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import fetch_item_pkg::*;
    import shared_pkg::*;
    import fetch_code_pkg::*;
    import rvc_ref_pkg::rvc_row_e;
    import rvc_ref_pkg::rvc_row_applies;
    import rvc_ref_pkg::rvc_expand_row;
    import rvc_ref_pkg::R_COUNT;

    typedef enum int {A_NONE, A_HIT, A_MISS} access_t;
    typedef enum int {X_WORD, X_LINE, X_PAGE} crossing_t;

    // Used by fetch_env_pkg.
    class fetch_subscriber extends uvm_subscriber #(fetch_item);

        `uvm_component_utils(fetch_subscriber)


        fetch_item sub_item;

        localparam int ITLB_MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;

        access_t   access;
        crossing_t crossing;
        bit        compressed;

        int ml_bins [];
        int va_bins [];
        int row_bins [];

        rvc_row_e             row;
        bit                   perm_hit;
        logic [MMU_VPN_W-1:0]  fill_vpn;
        logic [MMU_ASID_W-1:0] fill_asid;
        bit                    fill_u, fill_g;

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

            PCF_align_cg: coverpoint sub_item.PCF[1:0] iff(sub_item.rst)
            {
                bins word_aligned = {2'b00};
                bins halfword     = {2'b10};
            }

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
            HitItlbMiss_cg: coverpoint sub_item.ITLBMissF iff(sub_item.rst && access == A_HIT)
            {
                bins walk   = {1};
                bins mapped = {0};
            }
            HiFault_cg: coverpoint sub_item.FetchExcCauseD iff(sub_item.rst && sub_item.ValidD && sub_item.FetchExcD && sub_item.FetchExcHiD)
            {
                bins access = {InstrAccessFault};
                bins page   = {InstrPageFault};
            }
            HitRedirect_cg: coverpoint sub_item.FlushD iff(sub_item.rst && access == A_HIT)
            {
                bins redirect = {1};
                bins none     = {0};
            }
            Quadrant_cg: coverpoint {compressed, sub_item.ParcelF[1:0]} iff(sub_item.rst && sub_item.CacheHitRawF && access != A_HIT)
            {
                bins c_q0  = {3'b100};
                bins c_q1  = {3'b101};
                bins c_q2  = {3'b110};
                bins full  = {3'b011};
            }
            RvcRow_cg: coverpoint int'(row) iff(sub_item.rst && compressed && sub_item.CacheHitRawF && access != A_HIT)
            {
                bins form[] = row_bins;
            }
            Perm_cg: coverpoint {sub_item.MStatusSUM, sub_item.MStatusMXR, fill_u, sub_item.PrivMode == UserMode} iff(sub_item.rst && perm_hit)
            {
                bins sum_mxr_u_mode[] = {[0:15]};
            }
            Illegal_cg: coverpoint {sub_item.IsCompressedD, sub_item.InstructionD == 32'h0} iff(sub_item.rst && sub_item.ValidD && !sub_item.FetchExcD)
            {
                bins c_illegal = {2'b11};
                bins c_legal   = {2'b10};
            }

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
            FlushKind_cg: coverpoint {sub_item.TLBFlushAnyVA, sub_item.TLBFlushAnyAsid} iff(sub_item.rst && sub_item.TLBFlush)
            {
                bins all     = {2'b11};
                bins asid    = {2'b10};
                bins va      = {2'b01};
                bins va_asid = {2'b00};
            }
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
            HitModeLevel_cg: coverpoint {sub_item.SatpMode, sub_item.HitLevel}
                iff(sub_item.rst && sub_item.ITLBHit && sub_item.SatpMode != Bare && sub_item.PrivMode != MachineMode)
            {
                bins pair[] = ml_bins;
            }
            VaFault_cg: coverpoint {sub_item.SatpMode, sub_item.ITLBVAFault} iff(sub_item.rst)
            {
                bins pair[] = va_bins;
            }
            HitClass_cg: coverpoint sub_item.HitClass iff(sub_item.rst && sub_item.SatpMode != Bare && sub_item.PrivMode != MachineMode)
            {
                bins g_other_asid  = {3'd1};
                bins g_same_asid   = {3'd2};
                bins asid_match    = {3'd3};
                bins asid_mismatch = {3'd4};
            }
            FetchExc_cg: coverpoint sub_item.FetchExcCauseD iff(sub_item.rst && sub_item.ValidD && sub_item.FetchExcD)
            {
                bins access = {InstrAccessFault};
                bins page   = {InstrPageFault};
            }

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

        // Constructs the fetch_subscriber component with its name and parent.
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
            for (int r = 0; r < int'(R_COUNT); r++)
            begin
                if (rvc_row_applies(rvc_row_e'(r), FINAL_DATA_WIDTH))
                begin
                    row_bins = new[row_bins.size() + 1](row_bins);
                    row_bins[row_bins.size() - 1] = r;
                end
            end
            cvr_grp = new();
        endfunction

        // Classifies the fetch access type and samples the coverage groups.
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
            void'(rvc_expand_row(t.ParcelF, FINAL_DATA_WIDTH, row));
            perm_hit = (t.ITLBHit === 1'b1) && (t.SatpMode != Bare) && (t.PrivMode != MachineMode) &&
                       (t.PCF[MMU_VPN_W+11:12] == fill_vpn) && (fill_g || (fill_asid == t.SatpAsid));
            cvr_grp.sample();
            if (t.RefillI && !t.TLBFlush)
            begin
                fill_vpn  = t.RefillVPN;
                fill_asid = t.RefillAsid;
                fill_u    = t.RefillFlags[3];
                fill_g    = t.RefillFlags[6];
            end
        endfunction

    endclass:fetch_subscriber

endpackage: fetch_subscriber_pkg

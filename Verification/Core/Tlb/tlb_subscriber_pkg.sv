// =============================================================================
// tlb_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// TLB functional coverage: one covergroup sampled on every monitored item.
// Entry-dependent points (flags, level, index) are sampled on hits only.
//
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package tlb_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tlb_item_pkg::*;
    import shared_pkg::*;

    class tlb_subscriber extends uvm_subscriber #(tlb_item);

        `uvm_component_utils(tlb_subscriber)

        tlb_item sub_item;

        // {SatpMode, VAFault} pairs reachable at this XLEN (VAFault is constant 0 on RV32)
        int va_bins [];

        covergroup cvr_grp();

            // Outcome and maintenance inputs
            Hit_cg:        coverpoint sub_item.TLBHit     { bins miss = {0}; bins hit = {1}; }
            PageFault_cg:  coverpoint sub_item.PageFault iff (sub_item.TLBHit) { bins ok = {0}; bins fault = {1}; }
            Reset_cg:      coverpoint sub_item.rst        { bins asserted = {0}; bins released = {1}; }
            Flush_cg:      coverpoint sub_item.FlushEn    { bins lo = {0}; bins hi = {1}; }
            Refill_cg:     coverpoint sub_item.RefillEn   { bins lo = {0}; bins hi = {1}; }
            RefillLevel_cg: coverpoint sub_item.RefillLevel iff (sub_item.RefillEn) { bins lvl[] = {[0:TLB_MAX_LEVEL]}; }
            RefillG_cg:    coverpoint sub_item.RefillFlags[6] iff (sub_item.RefillEn) { bins non_g = {0}; bins g_page = {1}; }
            FlushRefill_cx: cross Flush_cg, Refill_cg;      // flush wins over a refill in the same cycle

            // Access context
            Mode_cg: coverpoint sub_item.Mode iff (sub_item.TLBHit) { bins user = {UserMode}; bins supervisor = {SupervisorMode}; }
            Sum_cg:  coverpoint sub_item.Sum  iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            Mxr_cg:  coverpoint sub_item.Mxr  iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            Type_cg: coverpoint {sub_item.IsFetch, sub_item.IsStore} iff (sub_item.TLBHit)
            {
                bins load  = {2'b00};
                bins store = {2'b01};
                bins fetch = {2'b10};
            }

            // Hit entry
            HitIdx_cg:   coverpoint sub_item.HitIdx iff (sub_item.TLBHit) { bins idx[TLB_ENTRIES] = {[0:TLB_ENTRIES-1]}; }
            HitLevel_cg: coverpoint sub_item.HitLevel iff (sub_item.TLBHit) { bins lvl[] = {[0:TLB_MAX_LEVEL]}; }
            R_cg: coverpoint sub_item.HitFlags[0] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            W_cg: coverpoint sub_item.HitFlags[1] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            X_cg: coverpoint sub_item.HitFlags[2] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            U_cg: coverpoint sub_item.HitFlags[3] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            A_cg: coverpoint sub_item.HitFlags[4] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            D_cg: coverpoint sub_item.HitFlags[5] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }

            // ASID / G: class of the lowest valid entry whose VPN matches the lookup (0 = none)
            VpnClass_cg: coverpoint sub_item.VpnClass { bins g_entry = {1}; bins asid_match = {2}; bins asid_mismatch = {3}; }
            VpnLevel_cg: coverpoint sub_item.VpnLevel iff (sub_item.VpnClass != 0) { bins lvl[] = {[0:TLB_MAX_LEVEL]}; }

            // SFENCE.VMA case = {FlushAnyVA, FlushAnyAsid}
            FlushCase_cg: coverpoint {sub_item.FlushAnyVA, sub_item.FlushAnyAsid} iff (sub_item.FlushEn && sub_item.rst)
            {
                bins all     = {2'b11};
                bins asid    = {2'b10};
                bins va      = {2'b01};
                bins va_asid = {2'b00};
            }
            FlushHitG_cg:  coverpoint sub_item.FlushHitG  { bins one = {1}; }
            FlushMissG_cg: coverpoint sub_item.FlushMissG { bins one = {1}; }
            FlushHitN_cg:  coverpoint sub_item.FlushHitN  { bins one = {1}; }
            FlushMissN_cg: coverpoint sub_item.FlushMissN { bins one = {1}; }

            // VAFault per mode: {SatpMode, VAFault}
            VaFault_cg: coverpoint {sub_item.SatpMode, sub_item.VAFault} { bins pair[] = va_bins; }

            // ── Crosses ──────────────────────────────────────────────────────
            HitIdx_x_Level_cx: cross HitIdx_cg, HitLevel_cg;
            Level_x_Type_cx:   cross HitLevel_cg, Type_cg;
            Level_x_Class_cx:  cross VpnLevel_cg, VpnClass_cg;             // hit per level x {G, ASID match, ASID mismatch}
            User_cx:           cross Mode_cg, Sum_cg, U_cg, Type_cg;       // U / SUM rule
            Perm_cx:           cross Type_cg, Mxr_cg, R_cg, W_cg, X_cg;    // R / W / X / MXR rule
            AD_cx:             cross Type_cg, A_cg, D_cg;                  // Svade rule
            Fault_x_Type_cx:   cross PageFault_cg, Type_cg;

            // flush case x {G, non-G} x {entry hit, entry not hit}; a G entry is never removed by an ASID flush
            // and an all-flush removes every entry (Priv §12.2.1)
            FlushHitG_cx:  cross FlushCase_cg, FlushHitG_cg  { illegal_bins asid_keeps_g = binsof(FlushCase_cg.asid) || binsof(FlushCase_cg.va_asid); }
            FlushMissG_cx: cross FlushCase_cg, FlushMissG_cg { illegal_bins all_removes  = binsof(FlushCase_cg.all); }
            FlushHitN_cx:  cross FlushCase_cg, FlushHitN_cg;
            FlushMissN_cx: cross FlushCase_cg, FlushMissN_cg { illegal_bins all_removes  = binsof(FlushCase_cg.all); }

        endgroup:cvr_grp

        function new (string name = "tlb_subscriber", uvm_component parent = null);
            super.new(name,parent);
            if (FINAL_DATA_WIDTH == 64)
                va_bins = '{int'({Bare, 1'b0}), int'({Sv39, 1'b0}), int'({Sv39, 1'b1}), int'({Sv48, 1'b0}), int'({Sv48, 1'b1}), int'({Sv57, 1'b0}), int'({Sv57, 1'b1})};
            else
                va_bins = '{int'({Bare, 1'b0}), int'({Sv32, 1'b0})};
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:tlb_subscriber

endpackage: tlb_subscriber_pkg

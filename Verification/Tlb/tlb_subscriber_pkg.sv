// =============================================================================
// tlb_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// TLB functional coverage: one covergroup sampled on every monitored item.
// Entry-dependent points (flags, megapage, index) are sampled on hits only.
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

        covergroup cvr_grp();

            // Outcome and maintenance inputs
            Hit_cg:        coverpoint sub_item.TLBHit     { bins miss = {0}; bins hit = {1}; }
            PageFault_cg:  coverpoint sub_item.PageFault iff (sub_item.TLBHit) { bins ok = {0}; bins fault = {1}; }
            Reset_cg:      coverpoint sub_item.rst        { bins asserted = {0}; bins released = {1}; }
            Flush_cg:      coverpoint sub_item.FlushAll   { bins lo = {0}; bins hi = {1}; }
            Refill_cg:     coverpoint sub_item.RefillEn   { bins lo = {0}; bins hi = {1}; }
            RefillMega_cg: coverpoint sub_item.RefillMega iff (sub_item.RefillEn) { bins page = {0}; bins mega = {1}; }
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
            HitIdx_cg:  coverpoint sub_item.HitIdx iff (sub_item.TLBHit) { bins idx[TLB_ENTRIES] = {[0:TLB_ENTRIES-1]}; }
            HitMega_cg: coverpoint sub_item.HitMega iff (sub_item.TLBHit) { bins page = {0}; bins mega = {1}; }
            R_cg: coverpoint sub_item.HitFlags[0] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            W_cg: coverpoint sub_item.HitFlags[1] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            X_cg: coverpoint sub_item.HitFlags[2] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            U_cg: coverpoint sub_item.HitFlags[3] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            A_cg: coverpoint sub_item.HitFlags[4] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }
            D_cg: coverpoint sub_item.HitFlags[5] iff (sub_item.TLBHit) { bins lo = {0}; bins hi = {1}; }

            // ── Crosses: one per fault rule ──────────────────────────────────
            HitIdx_x_Mega_cx: cross HitIdx_cg, HitMega_cg;
            Mega_x_Type_cx:   cross HitMega_cg, Type_cg;
            User_cx:          cross Mode_cg, Sum_cg, U_cg, Type_cg;       // U / SUM rule
            Perm_cx:          cross Type_cg, Mxr_cg, R_cg, W_cg, X_cg;    // R / W / X / MXR rule
            AD_cx:            cross Type_cg, A_cg, D_cg;                  // Svade rule
            Fault_x_Type_cx:  cross PageFault_cg, Type_cg;

        endgroup:cvr_grp

        function new (string name = "tlb_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:tlb_subscriber

endpackage: tlb_subscriber_pkg

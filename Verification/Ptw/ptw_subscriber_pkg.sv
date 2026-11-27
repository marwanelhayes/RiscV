// =============================================================================
// ptw_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// PTW functional coverage: one covergroup sampled on every completed walk.
//
// Covers the served side, the outcome, 4 KiB vs 4 MiB leaves, every walk-ending
// reason (each fault rule at each level, PTE-read access fault at both levels)
// crossed with the side, request priority (data first, instruction second), latency and fault hold time.
// The walker does not check permission, A/D or PPN range: those are TLB and PMP
// rules (B5.1, B5.3).
// =============================================================================
package ptw_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import ptw_item_pkg::*;

    class ptw_subscriber extends uvm_subscriber #(ptw_item);

        `uvm_component_utils(ptw_subscriber)

        ptw_item sub_item;

        covergroup cvr_grp();

            Side_cg: coverpoint sub_item.Side { bins instr = {0}; bins data = {1}; }

            Kind_cg: coverpoint sub_item.Kind
            {
                bins refill     = {K_REFILL};
                bins page_fault = {K_PAGE};
                bins acc_fault  = {K_ACC};
            }

            Leaf_cg: coverpoint sub_item.RefillMega iff (sub_item.Kind == K_REFILL)
            {
                bins page_4k = {0};
                bins mega_4m = {1};
            }

            Reason_cg: coverpoint sub_item.reason(sub_item.Side)
            {
                bins leaf_4k          = {R_LEAF4K};
                bins leaf_mega        = {R_MEGA};
                bins invalid_l1       = {R_INV1};
                bins invalid_l0       = {R_INV0};
                bins r0w1_l1          = {R_R0W1_1};
                bins r0w1_l0          = {R_R0W1_0};
                bins pointer_l0       = {R_PTR0};
                bins nonleaf_adu_l1   = {R_ADU1};
                bins nonleaf_adu_l0   = {R_ADU0};
                bins misaligned_mega  = {R_MIS};
                bins acc_fault_l1     = {R_ACC1};
                bins acc_fault_l0     = {R_ACC0};
            }

            Prio_cg: coverpoint {sub_item.Side, sub_item.ReqI && sub_item.ReqD, sub_item.Second}
            {
                bins single_instr = {3'b000};
                bins single_data  = {3'b100};
                bins data_wins    = {3'b110};
                bins instr_second = {3'b011};
            }

            Lat_cg:  coverpoint sub_item.Lat  { bins lat[]  = {[0:3]}; }
            Hold_cg: coverpoint sub_item.Hold iff (sub_item.Kind != K_REFILL) { bins hold[] = {[0:3]}; }

            Side_x_Reason_cx: cross Side_cg, Reason_cg;

        endgroup:cvr_grp

        function new (string name = "ptw_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:ptw_subscriber

endpackage: ptw_subscriber_pkg

// Used by ptw_env_pkg.
package ptw_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_env_pkg.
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

            Mode_cg: coverpoint sub_item.SatpMode
            {
                bins mode[] = {Sv32, Sv39, Sv48, Sv57} with (FINAL_DATA_WIDTH == 32 ? item == Sv32 : item != Sv32);
            }

            Asid_cg: coverpoint sub_item.SatpAsid
            {
                bins zero = {0};
                bins low  = {[1:255]};
                bins high = {[256:$]};
            }

            Level_cg: coverpoint sub_item.RefillLevel iff (sub_item.Kind == K_REFILL)
            {
                bins lvl[] = {[0:4]} with (item < (FINAL_DATA_WIDTH == 32 ? 2 : 5));
            }

            Case_cg: coverpoint sub_item.case_key()
            {
                bins c[] = {[0:CASE_KEYS-1]} with (case_ok(item));
            }

            Prio_cg: coverpoint {sub_item.Side, sub_item.ReqI && sub_item.ReqD, sub_item.Second}
            {
                bins single_instr = {3'b000};
                bins single_data  = {3'b100};
                bins data_wins    = {3'b110};
                bins instr_second = {3'b011};
            }

            Other_cg: coverpoint {sub_item.FirstD, sub_item.Second} iff (sub_item.OtherAt != 0)
            {
                bins instr_first = {2'b00};
                bins data_after  = {2'b01};
                bins data_first  = {2'b10};
                bins instr_after = {2'b11};
            }

            Lat_cg:  coverpoint sub_item.Lat  { bins lat[]  = {[0:3]}; bins above = {[4:63]}; bins longest = {64}; }
            Hold_cg: coverpoint sub_item.Hold iff (sub_item.Kind != K_REFILL) { bins hold[] = {[0:3]}; bins above = {[4:63]}; bins longest = {64}; }

        endgroup:cvr_grp

        covergroup vpn_edge with function sample (int lvl, bit side, logic [MMU_IDX_W-1:0] seg);
            Lvl_cg:  coverpoint lvl { bins lvl[] = {[0:4]} with (item < (FINAL_DATA_WIDTH == 32 ? 2 : 5)); }
            Side_cg: coverpoint side;
            Seg_cg:  coverpoint seg { bins zeros = {0}; bins ones = {{MMU_IDX_W{1'b1}}}; }
            Edge_cx: cross Lvl_cg, Side_cg, Seg_cg;
        endgroup:vpn_edge

        covergroup root_edge with function sample (logic [MMU_PPN_W-1:0] root);
            Root_cg: coverpoint root { bins lowest = {0}; bins highest = {{MMU_PPN_W{1'b1}}}; }
        endgroup:root_edge

        // Constructs the ptw_subscriber object and passes its name and parent to the base class.
        function new (string name = "ptw_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
            vpn_edge = new();
            root_edge = new();
        endfunction

        // Derives the walk outcome of each observed item and samples coverage.
        virtual function void write (T t);
            sub_item = t;
            sub_item.derive();
            cvr_grp.sample();
            root_edge.sample(sub_item.SatpPpn);
            if (sub_item.Kind == K_REFILL)
                for (int l = int'(sub_item.RefillLevel); l < vm_levels(sub_item.SatpMode); l++)
                    vpn_edge.sample(l, sub_item.Side, sub_item.vpn_seg(int'(sub_item.Side), l));
        endfunction

    endclass:ptw_subscriber

endpackage: ptw_subscriber_pkg

// Used by ptw_test_pkg.
package ptw_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_test_pkg.
    class ptw_seq extends base_seq #(ptw_item);

        `uvm_object_utils(ptw_seq)

        // Constructs the ptw_seq object and passes its name to the base class.
        function new (string name = "ptw_seq");
            super.new(name);
            num_items = 5000;
        endfunction:new

    endclass:ptw_seq

    // Used by ptw_test_pkg.
    class ptw_directed_seq extends base_seq #(ptw_item);

        `uvm_object_utils(ptw_directed_seq)

        // Constructs the ptw_directed_seq object and passes its name to the base class.
        function new (string name = "ptw_directed_seq");
            super.new(name);
        endfunction:new

        // Creates an item for one translation mode with free timing and reset controls.
        function void prepare (vm_mode_t mode);
            item = ptw_item::type_id::create("item");
            item.c_timing.constraint_mode(0);
            item.c_reset.constraint_mode(0);
            item.SatpMode = mode;
            item.SatpMode.rand_mode(0);
        endfunction:prepare

        // Walks to a level-0 leaf with one VPN field all zeros or all ones and the lowest or highest root page.
        task vpn_edges (vm_mode_t mode);
            logic [MMU_PPN_W-1:0] root;
            logic [MMU_VPN_W-1:0] field, walked, other;
            logic [FINAL_DATA_WIDTH-1:0] va_i, va_d;
            for (int lvl = 0; lvl < vm_levels(mode); lvl++)
                for (int k = 0; k < 8; k++)
                begin
                    root   = (k >= 4) ? '1 : '0;
                    field  = ((MMU_VPN_W'(1) << MMU_IDX_W) - 1'b1) << (lvl * MMU_IDX_W);
                    walked = MMU_VPN_W'({$urandom, $urandom});
                    walked = (k % 4 >= 2) ? (walked | field) : (walked & ~field);
                    other  = ~walked;
                    va_i   = FINAL_DATA_WIDTH'({(k % 2 == 0) ? walked : other, 12'h000});
                    va_d   = FINAL_DATA_WIDTH'({(k % 2 == 0) ? other : walked, 12'h000});
                    prepare(mode);
                    start_item(item);
                    if (!item.randomize() with {ReqI == (k % 2 == 0); ReqD == (k % 2 == 1); ResetAt == 0; Lat <= 1; Hold == 0;
                                                foreach (EndLvl[s]) EndLvl[s] == 0;
                                                foreach (K[s, l]) (l == 0) -> K[s][l] == PK_LEAF;
                                                foreach (Acc[s, l]) Acc[s][l] == 0;
                                                SatpPpn == root; VAddr[0] == va_i; VAddr[1] == va_d;})
                        `uvm_fatal(get_type_name(), "Cannot randomize VPN edge item")
                    finish_item(item);
                end
        endtask:vpn_edges

        // Walks with a long memory latency and with a long wait before the fault is cleared.
        task long_waits (vm_mode_t mode);
            int unsigned waits [] = '{4, 16, 63, 64};
            foreach (waits[i])
                repeat (8)
                begin
                    prepare(mode);
                    start_item(item);
                    if (!item.randomize() with {Lat == waits[i]; Hold == waits[i]; ResetAt == 0;})
                        `uvm_fatal(get_type_name(), "Cannot randomize long wait item")
                    finish_item(item);
                end
        endtask:long_waits

        // Resets the walker a given number of cycles after the request, then runs one normal walk.
        task resets (vm_mode_t mode);
            for (int at = 1; at <= 24; at++)
            begin
                prepare(mode);
                start_item(item);
                if (!item.randomize() with {ResetAt == at; Lat <= 3; Hold == 3; OtherAt == 0;})
                    `uvm_fatal(get_type_name(), "Cannot randomize reset item")
                finish_item(item);
                prepare(mode);
                start_item(item);
                if (!item.randomize() with {ResetAt == 0; Lat <= 3; Hold <= 3;})
                    `uvm_fatal(get_type_name(), "Cannot randomize item after reset")
                finish_item(item);
            end
        endtask:resets

        // Runs every directed group in each translation mode of the build.
        virtual task body ();
            vm_mode_t modes [$];
            if (FINAL_DATA_WIDTH == 32)
                modes.push_back(Sv32);
            else
            begin
                modes.push_back(Sv39);
                modes.push_back(Sv48);
                modes.push_back(Sv57);
            end
            foreach (modes[i])
            begin
                vpn_edges(modes[i]);
                long_waits(modes[i]);
                resets(modes[i]);
            end
            `uvm_info("DIRECTED", "DIRECTED ptw_vpn_edges", UVM_LOW)
            `uvm_info("DIRECTED", "DIRECTED ptw_long_waits", UVM_LOW)
            `uvm_info("DIRECTED", "DIRECTED ptw_reset_in_walk", UVM_LOW)
        endtask:body

    endclass:ptw_directed_seq

endpackage:ptw_seq_pkg

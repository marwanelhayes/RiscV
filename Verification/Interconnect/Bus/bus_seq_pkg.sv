// Used by bus_test_pkg.
package bus_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_test.
    class bus_seq extends base_seq #(bus_item);

        `uvm_object_utils(bus_seq)

        // Constructs the bus_seq.
        function new (string name = "bus_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        // Randomizes the item with the constraints that keep an overlapped read and write item pair legal.
        virtual function bit randomize_item ();
            return item.randomize() with
            {
                ovl_wr.rst == 1'b1;
                ovl_wr.write == 1'b1;
                ovl_wr.ovl == 1'b0;
                ovl -> (rst && !write && !bready_early && aw_delay == 0 && ovl_wr.aw_delay == 0 && ovl_wr.w_delay == 0);
                ovl -> (kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART} && ovl_wr.kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART});
                ovl -> ((kind == K_CLINT) == (ovl_wr.kind == K_CLINT));
                ovl -> (kind == K_CLINT || kind != ovl_wr.kind);
                ovl -> ((addr >> 3) != (ovl_wr.addr >> 3));
            };
        endfunction:randomize_item

    endclass:bus_seq

endpackage:bus_seq_pkg

// Used by fetch_test_pkg.
package fetch_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import fetch_item_pkg::*;

    // Used by fetch_test_pkg.
    class fetch_seq extends base_seq #(fetch_item);

        `uvm_object_utils(fetch_seq)

        // Constructs the fetch_seq object with its name.
        function new (string name = "fetch_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:fetch_seq

endpackage:fetch_seq_pkg

// Used by decode_test_pkg.
package decode_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_test_pkg.
    class decode_seq extends base_seq #(decode_item);

        `uvm_object_utils(decode_seq)

        // Constructs the decode_seq object with its name.
        function new (string name = "decode_seq");
            super.new(name);
            num_items = 100000;
        endfunction:new

    endclass:decode_seq

endpackage:decode_seq_pkg

// Used by writeback_test_pkg.
package writeback_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_test_pkg.
    class writeback_seq extends base_seq #(writeback_item);

        `uvm_object_utils(writeback_seq)

        // Constructs the writeback_seq object and passes its name to the base class.
        function new (string name = "writeback_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:writeback_seq

endpackage:writeback_seq_pkg

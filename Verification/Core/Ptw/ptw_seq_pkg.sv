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

endpackage:ptw_seq_pkg

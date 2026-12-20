// Used by execute_test_pkg.
package execute_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_test_pkg.
    class execute_seq extends base_seq #(execute_item);

        `uvm_object_utils(execute_seq)

        // Constructs the execute_seq object with its name.
        function new (string name = "execute_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:execute_seq

endpackage:execute_seq_pkg

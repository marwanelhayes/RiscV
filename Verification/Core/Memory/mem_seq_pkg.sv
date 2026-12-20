// Used by mem_test_pkg.
package mem_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_test as the sequence type.
    class mem_seq extends base_seq #(mem_item);

        `uvm_object_utils(mem_seq)

        // Constructs the memory sequence and sets its item count.
        function new (string name = "mem_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:mem_seq

    // Instantiated in mem_test as main_sequence_no_rst.
    class mem_seq_no_rst extends base_seq #(mem_item);

        `uvm_object_utils(mem_seq_no_rst)

        // Constructs the reset-free memory sequence and sets its item count.
        function new (string name = "mem_seq_no_rst");
            super.new(name);
            num_items = 250000;
        endfunction:new

        // Randomizes one item with the reset flag set.
        virtual function bit randomize_item ();
            return item.randomize() with {item.rst == 1;};
        endfunction:randomize_item

    endclass:mem_seq_no_rst

endpackage:mem_seq_pkg

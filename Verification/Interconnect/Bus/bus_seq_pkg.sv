// =============================================================================
// bus_seq_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus sequences.
//
// bus_seq: 20000 fully random items.
// The item loop comes from tb_base_pkg::base_seq.
// =============================================================================
package bus_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // =========================================================================
    // bus_seq: 20000 random SoC bus items
    // =========================================================================
    class bus_seq extends base_seq #(bus_item);

        `uvm_object_utils(bus_seq)

        function new (string name = "bus_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

    endclass:bus_seq

endpackage:bus_seq_pkg

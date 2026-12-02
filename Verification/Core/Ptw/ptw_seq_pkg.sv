// =============================================================================
// ptw_seq_pkg.sv
// -----------------------------------------------------------------------------
// PTW sequences.
//
// ptw_seq: 5000 random walk scenarios.
// The item loop comes from tb_base_pkg::base_seq.
// =============================================================================
package ptw_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // =========================================================================
    // ptw_seq: 5000 random PTW items
    // =========================================================================
    class ptw_seq extends base_seq #(ptw_item);

        `uvm_object_utils(ptw_seq)

        function new (string name = "ptw_seq");
            super.new(name);
            num_items = 5000;
        endfunction:new

    endclass:ptw_seq

endpackage:ptw_seq_pkg

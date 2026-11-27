// =============================================================================
// ptw_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// PTW scoreboard: in-order comparison of monitored and predicted items.
// The reference model is ptw_predictor; ptw_item::do_compare picks the fields.
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package ptw_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // =========================================================================
    // ptw_scoreboard: in-order comparator for the PTW
    // =========================================================================
    class ptw_scoreboard extends base_scoreboard #(ptw_item);

        `uvm_component_utils(ptw_scoreboard)

        function new (string name = "ptw_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_scoreboard

endpackage:ptw_scoreboard_pkg

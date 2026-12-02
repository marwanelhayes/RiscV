// =============================================================================
// pmp_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// PMP scoreboard: in-order comparison of monitored and predicted items.
// The reference model is pmp_predictor; pmp_item::do_compare picks the fields.
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package pmp_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // =========================================================================
    // pmp_scoreboard: in-order comparator for the PMP
    // =========================================================================
    class pmp_scoreboard extends base_scoreboard #(pmp_item);

        `uvm_component_utils(pmp_scoreboard)

        function new (string name = "pmp_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_scoreboard

endpackage:pmp_scoreboard_pkg

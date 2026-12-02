// =============================================================================
// plic_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// PLIC scoreboard: in-order, cycle-by-cycle comparison of monitored and
// predicted items. The reference model is plic_predictor; plic_item::do_compare
// picks the fields.
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package plic_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_scoreboard: in-order comparator for the PLIC
    // =========================================================================
    class plic_scoreboard extends base_scoreboard #(plic_item);

        `uvm_component_utils(plic_scoreboard)

        function new (string name = "plic_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_scoreboard

endpackage:plic_scoreboard_pkg

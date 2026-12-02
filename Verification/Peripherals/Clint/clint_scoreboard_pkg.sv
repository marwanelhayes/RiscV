// =============================================================================
// clint_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// CLINT scoreboard: in-order comparison of monitored and predicted items, one
// pair per clock. The reference model is clint_predictor; clint_item::do_compare
// picks the fields (MTime, MTimerIrq, MSoftIrq, PReady, PSlvErr, PRData of a read access).
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package clint_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // =========================================================================
    // clint_scoreboard: in-order comparator for the CLINT
    // =========================================================================
    class clint_scoreboard extends base_scoreboard #(clint_item);

        `uvm_component_utils(clint_scoreboard)

        function new (string name = "clint_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_scoreboard

endpackage:clint_scoreboard_pkg

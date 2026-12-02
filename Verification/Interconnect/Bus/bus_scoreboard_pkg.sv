// =============================================================================
// bus_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus scoreboard: in-order comparison of monitored and predicted items.
// The reference model is bus_predictor; bus_item::do_compare picks the fields.
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package bus_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // =========================================================================
    // bus_scoreboard: in-order comparator for the SoC bus
    // =========================================================================
    class bus_scoreboard extends base_scoreboard #(bus_item);

        `uvm_component_utils(bus_scoreboard)

        function new (string name = "bus_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_scoreboard

endpackage:bus_scoreboard_pkg

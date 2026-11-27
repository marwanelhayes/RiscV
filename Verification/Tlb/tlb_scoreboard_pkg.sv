// =============================================================================
// tlb_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// TLB scoreboard: in-order comparison of monitored and predicted items.
// The reference model is tlb_predictor; tlb_item::do_compare picks the fields.
//
// All behaviour is inherited from tb_base_pkg::base_scoreboard.
// =============================================================================
package tlb_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // =========================================================================
    // tlb_scoreboard: in-order comparator for the TLB
    // =========================================================================
    class tlb_scoreboard extends base_scoreboard #(tlb_item);

        `uvm_component_utils(tlb_scoreboard)

        function new (string name = "tlb_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_scoreboard

endpackage:tlb_scoreboard_pkg

// Used by tlb_env_pkg.
package tlb_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // Used by tlb_env_pkg.
    class tlb_scoreboard extends base_scoreboard #(tlb_item);

        `uvm_component_utils(tlb_scoreboard)

        // Constructs the tlb_scoreboard object and passes its name and parent to the base class.
        function new (string name = "tlb_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_scoreboard

endpackage:tlb_scoreboard_pkg

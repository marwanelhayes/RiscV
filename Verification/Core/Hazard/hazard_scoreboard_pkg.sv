// Used by hazard_env_pkg.
package hazard_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import hazard_item_pkg::*;

    // Used by hazard_env_pkg.
    class hazard_scoreboard extends base_scoreboard #(hazard_item);

        `uvm_component_utils(hazard_scoreboard)

        // Constructs the hazard_scoreboard object and passes its name and parent to the base class.
        function new (string name = "hazard_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:hazard_scoreboard

endpackage:hazard_scoreboard_pkg

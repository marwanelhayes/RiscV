// Used by flp_env_pkg.
package flp_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import flp_item_pkg::*;

    // Used by flp_env_pkg.
    class flp_scoreboard extends base_scoreboard #(flp_item);

        `uvm_component_utils(flp_scoreboard)

        // Constructs the flp_scoreboard component with its name and parent.
        function new (string name = "flp_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:flp_scoreboard

endpackage:flp_scoreboard_pkg

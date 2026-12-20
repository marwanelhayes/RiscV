// Used by clint_env_pkg.
package clint_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_env as the scoreboard.
    class clint_scoreboard extends base_scoreboard #(clint_item);

        `uvm_component_utils(clint_scoreboard)

        // Constructs the scoreboard component.
        function new (string name = "clint_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_scoreboard

endpackage:clint_scoreboard_pkg

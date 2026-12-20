// Used by execute_env_pkg.
package execute_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_env_pkg.
    class execute_scoreboard extends base_scoreboard #(execute_item);

        `uvm_component_utils(execute_scoreboard)

        // Constructs the execute_scoreboard component with its name and parent.
        function new (string name = "execute_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:execute_scoreboard

endpackage:execute_scoreboard_pkg

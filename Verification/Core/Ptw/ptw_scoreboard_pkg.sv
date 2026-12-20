// Used by ptw_env_pkg.
package ptw_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_env_pkg.
    class ptw_scoreboard extends base_scoreboard #(ptw_item);

        `uvm_component_utils(ptw_scoreboard)

        // Constructs the ptw_scoreboard object and passes its name and parent to the base class.
        function new (string name = "ptw_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_scoreboard

endpackage:ptw_scoreboard_pkg

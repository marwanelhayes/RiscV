// Used by pmp_env_pkg.
package pmp_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // Used by pmp_env_pkg.
    class pmp_scoreboard extends base_scoreboard #(pmp_item);

        `uvm_component_utils(pmp_scoreboard)

        // Constructs the pmp_scoreboard object and passes its name and parent to the base class.
        function new (string name = "pmp_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_scoreboard

endpackage:pmp_scoreboard_pkg

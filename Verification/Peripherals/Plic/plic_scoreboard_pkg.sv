// Used by plic_env_pkg.
package plic_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_env_pkg as the scoreboard parameter of plic_env.
    class plic_scoreboard extends base_scoreboard #(plic_item);

        `uvm_component_utils(plic_scoreboard)

        // Creates the scoreboard with its UVM name and parent.
        function new (string name = "plic_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_scoreboard

endpackage:plic_scoreboard_pkg

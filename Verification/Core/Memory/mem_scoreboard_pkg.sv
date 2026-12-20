// Used by mem_env_pkg.
package mem_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_env as the scoreboard type.
    class mem_scoreboard extends base_scoreboard #(mem_item);

        `uvm_component_utils(mem_scoreboard)

        // Constructs the memory scoreboard with the given name and parent.
        function new (string name = "mem_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:mem_scoreboard

endpackage:mem_scoreboard_pkg

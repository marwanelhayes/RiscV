// Used by bus_env_pkg.
package bus_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_env.
    class bus_scoreboard extends base_scoreboard #(bus_item);

        `uvm_component_utils(bus_scoreboard)

        // Constructs the bus_scoreboard.
        function new (string name = "bus_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_scoreboard

endpackage:bus_scoreboard_pkg

// Used by fetch_env_pkg.
package fetch_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import fetch_item_pkg::*;

    // Used by fetch_env_pkg.
    class fetch_scoreboard extends base_scoreboard #(fetch_item);

        `uvm_component_utils(fetch_scoreboard)

        // Constructs the fetch_scoreboard component with its name and parent.
        function new (string name = "fetch_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:fetch_scoreboard

endpackage:fetch_scoreboard_pkg

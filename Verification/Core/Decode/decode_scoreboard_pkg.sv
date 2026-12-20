// Used by decode_env_pkg.
package decode_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_env_pkg.
    class decode_scoreboard extends base_scoreboard #(decode_item);

        `uvm_component_utils(decode_scoreboard)

        // Constructs the decode_scoreboard component with its name and parent.
        function new (string name = "decode_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:decode_scoreboard

endpackage:decode_scoreboard_pkg

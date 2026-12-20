// Used by writeback_env_pkg.
package writeback_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_env_pkg.
    class writeback_scoreboard extends base_scoreboard #(writeback_item);

        `uvm_component_utils(writeback_scoreboard)

        // Constructs the writeback_scoreboard object and passes its name and parent to the base class.
        function new (string name = "writeback_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:writeback_scoreboard

endpackage:writeback_scoreboard_pkg

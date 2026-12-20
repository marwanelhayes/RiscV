// Used by csr_env_pkg.
package csr_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_env as the scoreboard type.
    class csr_scoreboard extends base_scoreboard #(csr_item);

        `uvm_component_utils(csr_scoreboard)

        // Constructs the CSR scoreboard with the given name and parent.
        function new (string name = "csr_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:csr_scoreboard

endpackage:csr_scoreboard_pkg

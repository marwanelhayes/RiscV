// Used by decode_agent_pkg.
package decode_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_agent_pkg.
    class decode_monitor extends base_monitor #(decode_item, virtual decode_interface);

        `uvm_component_utils(decode_monitor)

        // Constructs the decode_monitor component with its name and parent.
        function new (string name = "decode_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:decode_monitor

endpackage:decode_monitor_pkg

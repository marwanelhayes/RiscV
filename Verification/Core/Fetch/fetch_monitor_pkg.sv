// Used by fetch_agent_pkg.
package fetch_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import fetch_item_pkg::*;

    // Used by fetch_agent_pkg.
    class fetch_monitor extends base_monitor #(fetch_item, virtual fetch_interface);

        `uvm_component_utils(fetch_monitor)

        // Constructs the fetch_monitor component with its name and parent.
        function new (string name = "fetch_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:fetch_monitor

endpackage:fetch_monitor_pkg

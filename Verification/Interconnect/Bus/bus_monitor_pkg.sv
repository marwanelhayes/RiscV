// Used by bus_agent_pkg.
package bus_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_agent.
    class bus_monitor extends base_monitor #(bus_item, virtual bus_interface);

        `uvm_component_utils(bus_monitor)

        // Constructs the bus_monitor.
        function new (string name = "bus_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_monitor

endpackage:bus_monitor_pkg

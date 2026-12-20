// Used by bus_env_pkg.
package bus_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_driver_pkg::*;
    import bus_monitor_pkg::*;
    import bus_config_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_env.
    class bus_agent extends base_agent #(bus_item, bus_driver, bus_monitor, bus_config);

        `uvm_component_utils(bus_agent)

        // Constructs the bus_agent.
        function new (string name = "bus_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_agent

endpackage:bus_agent_pkg

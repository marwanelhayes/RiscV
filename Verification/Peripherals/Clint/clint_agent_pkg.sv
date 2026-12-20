// Used by clint_env_pkg.
package clint_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_driver_pkg::*;
    import clint_monitor_pkg::*;
    import clint_config_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_env as the agent.
    class clint_agent extends base_agent #(clint_item, clint_driver, clint_monitor, clint_config);

        `uvm_component_utils(clint_agent)

        // Constructs the agent component.
        function new (string name = "clint_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_agent

endpackage:clint_agent_pkg

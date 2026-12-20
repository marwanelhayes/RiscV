// Used by plic_env_pkg.
package plic_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_driver_pkg::*;
    import plic_monitor_pkg::*;
    import plic_config_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_env_pkg as the agent parameter of plic_env.
    class plic_agent extends base_agent #(plic_item, plic_driver, plic_monitor, plic_config);

        `uvm_component_utils(plic_agent)

        // Creates the agent with its UVM name and parent.
        function new (string name = "plic_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_agent

endpackage:plic_agent_pkg

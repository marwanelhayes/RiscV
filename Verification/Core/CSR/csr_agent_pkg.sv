// Used by csr_env_pkg.
package csr_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import csr_driver_pkg::*;
    import csr_monitor_pkg::*;
    import csr_config_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_env as the agent type.
    class csr_agent extends base_agent #(csr_item, csr_driver, csr_monitor, csr_config);

        `uvm_component_utils(csr_agent)

        // Constructs the CSR agent with the given name and parent.
        function new (string name = "csr_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:csr_agent

endpackage:csr_agent_pkg

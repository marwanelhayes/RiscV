// Used by flp_env_pkg.
package flp_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import flp_driver_pkg::*;
    import flp_monitor_pkg::*;
    import flp_config_pkg::*;
    import flp_item_pkg::*;

    // Used by flp_env_pkg.
    class flp_agent extends base_agent #(flp_item, flp_driver, flp_monitor, flp_config);

        `uvm_component_utils(flp_agent)

        // Constructs the flp_agent component with its name and parent.
        function new (string name = "flp_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:flp_agent

endpackage:flp_agent_pkg

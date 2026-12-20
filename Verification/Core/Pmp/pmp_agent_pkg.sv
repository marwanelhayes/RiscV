// Used by pmp_env_pkg.
package pmp_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_driver_pkg::*;
    import pmp_monitor_pkg::*;
    import pmp_config_pkg::*;
    import pmp_item_pkg::*;

    // Used by pmp_env_pkg.
    class pmp_agent extends base_agent #(pmp_item, pmp_driver, pmp_monitor, pmp_config);

        `uvm_component_utils(pmp_agent)

        // Constructs the pmp_agent object and passes its name and parent to the base class.
        function new (string name = "pmp_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_agent

endpackage:pmp_agent_pkg

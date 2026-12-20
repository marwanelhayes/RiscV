// Used by tlb_env_pkg.
package tlb_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_driver_pkg::*;
    import tlb_monitor_pkg::*;
    import tlb_config_pkg::*;
    import tlb_item_pkg::*;

    // Used by tlb_env_pkg.
    class tlb_agent extends base_agent #(tlb_item, tlb_driver, tlb_monitor, tlb_config);

        `uvm_component_utils(tlb_agent)

        // Constructs the tlb_agent object and passes its name and parent to the base class.
        function new (string name = "tlb_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_agent

endpackage:tlb_agent_pkg

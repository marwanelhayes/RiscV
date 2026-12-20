// Used by hazard_agent_pkg.
package hazard_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import hazard_item_pkg::*;

    // Used by hazard_agent_pkg.
    class hazard_monitor extends base_monitor #(hazard_item, virtual hazard_interface);

        `uvm_component_utils(hazard_monitor)

        // Constructs the hazard_monitor object and passes its name and parent to the base class.
        function new (string name = "hazard_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:hazard_monitor

endpackage:hazard_monitor_pkg

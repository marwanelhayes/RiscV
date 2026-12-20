// Used by clint_agent_pkg.
package clint_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_agent as the monitor.
    class clint_monitor extends base_monitor #(clint_item, virtual clint_interface);

        `uvm_component_utils(clint_monitor)

        // Constructs the monitor component.
        function new (string name = "clint_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_monitor

endpackage:clint_monitor_pkg

// Used by plic_agent_pkg.
package plic_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_agent_pkg as the monitor parameter of plic_agent.
    class plic_monitor extends base_monitor #(plic_item, virtual plic_interface);

        `uvm_component_utils(plic_monitor)

        // Creates the monitor with its UVM name and parent.
        function new (string name = "plic_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_monitor

endpackage:plic_monitor_pkg

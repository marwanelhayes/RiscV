// Used by pmp_agent_pkg.
package pmp_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // Used by pmp_agent_pkg.
    class pmp_monitor extends base_monitor #(pmp_item, virtual pmp_interface);

        `uvm_component_utils(pmp_monitor)

        // Constructs the pmp_monitor object and passes its name and parent to the base class.
        function new (string name = "pmp_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_monitor

endpackage:pmp_monitor_pkg

// Used by tlb_agent_pkg.
package tlb_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // Used by tlb_agent_pkg.
    class tlb_monitor extends base_monitor #(tlb_item, virtual tlb_interface);

        `uvm_component_utils(tlb_monitor)

        // Constructs the tlb_monitor object and passes its name and parent to the base class.
        function new (string name = "tlb_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_monitor

endpackage:tlb_monitor_pkg

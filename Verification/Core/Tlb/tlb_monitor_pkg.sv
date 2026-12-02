// =============================================================================
// tlb_monitor_pkg.sv
// -----------------------------------------------------------------------------
// TLB monitor: samples tlb_interface and publishes each tlb_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package tlb_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // =========================================================================
    // tlb_monitor: sample the TLB and publish a copy of each item
    // =========================================================================
    class tlb_monitor extends base_monitor #(tlb_item, virtual tlb_interface);

        `uvm_component_utils(tlb_monitor)

        function new (string name = "tlb_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_monitor

endpackage:tlb_monitor_pkg

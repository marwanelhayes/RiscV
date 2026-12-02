// =============================================================================
// pmp_monitor_pkg.sv
// -----------------------------------------------------------------------------
// PMP monitor: samples pmp_interface and publishes each pmp_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package pmp_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // =========================================================================
    // pmp_monitor: sample the PMP and publish a copy of each item
    // =========================================================================
    class pmp_monitor extends base_monitor #(pmp_item, virtual pmp_interface);

        `uvm_component_utils(pmp_monitor)

        function new (string name = "pmp_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_monitor

endpackage:pmp_monitor_pkg

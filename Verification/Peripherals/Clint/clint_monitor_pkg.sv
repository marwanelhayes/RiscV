// =============================================================================
// clint_monitor_pkg.sv
// -----------------------------------------------------------------------------
// CLINT monitor: samples clint_interface every clock and publishes each clint_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package clint_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // =========================================================================
    // clint_monitor: sample the CLINT port and publish a copy of each item
    // =========================================================================
    class clint_monitor extends base_monitor #(clint_item, virtual clint_interface);

        `uvm_component_utils(clint_monitor)

        function new (string name = "clint_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_monitor

endpackage:clint_monitor_pkg

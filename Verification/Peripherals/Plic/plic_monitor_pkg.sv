// =============================================================================
// plic_monitor_pkg.sv
// -----------------------------------------------------------------------------
// PLIC monitor: samples plic_interface every clock and publishes each cycle as
// a plic_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package plic_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_monitor: sample the PLIC bus and publish a copy of each cycle
    // =========================================================================
    class plic_monitor extends base_monitor #(plic_item, virtual plic_interface);

        `uvm_component_utils(plic_monitor)

        function new (string name = "plic_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_monitor

endpackage:plic_monitor_pkg

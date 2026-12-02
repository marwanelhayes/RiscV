// =============================================================================
// bus_monitor_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus monitor: samples bus_interface and publishes each bus_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package bus_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // =========================================================================
    // bus_monitor: sample the SoC bus and publish a copy of each item
    // =========================================================================
    class bus_monitor extends base_monitor #(bus_item, virtual bus_interface);

        `uvm_component_utils(bus_monitor)

        function new (string name = "bus_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_monitor

endpackage:bus_monitor_pkg

// =============================================================================
// ptw_monitor_pkg.sv
// -----------------------------------------------------------------------------
// PTW monitor: samples ptw_interface and publishes each ptw_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package ptw_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // =========================================================================
    // ptw_monitor: sample the PTW and publish a copy of each item
    // =========================================================================
    class ptw_monitor extends base_monitor #(ptw_item, virtual ptw_interface);

        `uvm_component_utils(ptw_monitor)

        function new (string name = "ptw_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_monitor

endpackage:ptw_monitor_pkg

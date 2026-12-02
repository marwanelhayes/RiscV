// =============================================================================
// uart_monitor_pkg.sv
// -----------------------------------------------------------------------------
// UART monitor: samples uart_interface every clock and publishes each uart_item.
//
// All behaviour is inherited from tb_base_pkg::base_monitor.
// =============================================================================
package uart_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // =========================================================================
    // uart_monitor: sample the UART pins and publish a copy of each cycle
    // =========================================================================
    class uart_monitor extends base_monitor #(uart_item, virtual uart_interface);

        `uvm_component_utils(uart_monitor)

        function new (string name = "uart_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_monitor

endpackage:uart_monitor_pkg

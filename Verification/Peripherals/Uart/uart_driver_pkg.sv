// =============================================================================
// uart_driver_pkg.sv
// -----------------------------------------------------------------------------
// UART driver: APB master (setup and access phases) and RX injection, played by
// uart_interface.drv2intf.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package uart_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // =========================================================================
    // uart_driver: drive UART stimulus through the virtual interface
    // =========================================================================
    class uart_driver extends base_driver #(uart_item, virtual uart_interface);

        `uvm_component_utils(uart_driver)

        function new (string name = "uart_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_driver

endpackage:uart_driver_pkg

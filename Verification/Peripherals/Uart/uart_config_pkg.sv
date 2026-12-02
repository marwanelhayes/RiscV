// =============================================================================
// uart_config_pkg.sv
// -----------------------------------------------------------------------------
// UART environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package uart_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // uart_config: agent mode and uart_interface handle
    // =========================================================================
    class uart_config extends base_config #(virtual uart_interface);

        `uvm_object_utils(uart_config)

        function new (string name = "uart_config");
            super.new(name);
        endfunction:new

    endclass:uart_config

endpackage:uart_config_pkg

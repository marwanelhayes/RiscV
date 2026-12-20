// Used by uart_agent_pkg.
package uart_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_agent_pkg as the driver parameter of uart_agent.
    class uart_driver extends base_driver #(uart_item, virtual uart_interface);

        `uvm_component_utils(uart_driver)

        // Creates the driver with its UVM name and parent.
        function new (string name = "uart_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_driver

endpackage:uart_driver_pkg

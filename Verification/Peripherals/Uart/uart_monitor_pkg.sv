// Used by uart_agent_pkg.
package uart_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_agent_pkg as the monitor parameter of uart_agent.
    class uart_monitor extends base_monitor #(uart_item, virtual uart_interface);

        `uvm_component_utils(uart_monitor)

        // Creates the monitor with its UVM name and parent.
        function new (string name = "uart_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_monitor

endpackage:uart_monitor_pkg

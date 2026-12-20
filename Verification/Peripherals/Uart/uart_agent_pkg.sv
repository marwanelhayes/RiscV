// Used by uart_env_pkg.
package uart_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;
    import uart_config_pkg::*;
    import uart_driver_pkg::*;
    import uart_monitor_pkg::*;

    // Used by uart_env_pkg as the agent parameter of uart_env.
    class uart_agent extends base_agent #(uart_item, uart_driver, uart_monitor, uart_config);

        `uvm_component_utils(uart_agent)

        // Creates the agent with its UVM name and parent.
        function new (string name = "uart_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_agent

endpackage:uart_agent_pkg

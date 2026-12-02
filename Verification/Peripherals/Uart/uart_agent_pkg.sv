// =============================================================================
// uart_agent_pkg.sv
// -----------------------------------------------------------------------------
// UART agent: driver, sequencer and monitor.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package uart_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;
    import uart_config_pkg::*;
    import uart_driver_pkg::*;
    import uart_monitor_pkg::*;

    // =========================================================================
    // uart_agent: UART driver, sequencer and monitor
    // =========================================================================
    class uart_agent extends base_agent #(uart_item, uart_driver, uart_monitor, uart_config);

        `uvm_component_utils(uart_agent)

        function new (string name = "uart_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_agent

endpackage:uart_agent_pkg

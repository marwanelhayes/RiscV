// =============================================================================
// clint_agent_pkg.sv
// -----------------------------------------------------------------------------
// CLINT agent: driver and sequencer when active, monitor always.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package clint_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_driver_pkg::*;
    import clint_monitor_pkg::*;
    import clint_config_pkg::*;
    import clint_item_pkg::*;

    // =========================================================================
    // clint_agent: CLINT driver, sequencer and monitor
    // =========================================================================
    class clint_agent extends base_agent #(clint_item, clint_driver, clint_monitor, clint_config);

        `uvm_component_utils(clint_agent)

        function new (string name = "clint_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_agent

endpackage:clint_agent_pkg

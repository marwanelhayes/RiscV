// =============================================================================
// plic_agent_pkg.sv
// -----------------------------------------------------------------------------
// PLIC agent: driver and sequencer when active, monitor always.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package plic_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_driver_pkg::*;
    import plic_monitor_pkg::*;
    import plic_config_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_agent: PLIC driver, sequencer and monitor
    // =========================================================================
    class plic_agent extends base_agent #(plic_item, plic_driver, plic_monitor, plic_config);

        `uvm_component_utils(plic_agent)

        function new (string name = "plic_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_agent

endpackage:plic_agent_pkg

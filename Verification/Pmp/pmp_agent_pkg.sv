// =============================================================================
// pmp_agent_pkg.sv
// -----------------------------------------------------------------------------
// PMP agent: driver and sequencer when active, monitor always.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package pmp_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_driver_pkg::*;
    import pmp_monitor_pkg::*;
    import pmp_config_pkg::*;
    import pmp_item_pkg::*;

    // =========================================================================
    // pmp_agent: PMP driver, sequencer and monitor
    // =========================================================================
    class pmp_agent extends base_agent #(pmp_item, pmp_driver, pmp_monitor, pmp_config);

        `uvm_component_utils(pmp_agent)

        function new (string name = "pmp_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_agent

endpackage:pmp_agent_pkg

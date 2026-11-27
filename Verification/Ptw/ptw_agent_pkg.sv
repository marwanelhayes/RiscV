// =============================================================================
// ptw_agent_pkg.sv
// -----------------------------------------------------------------------------
// PTW agent: driver and sequencer when active, monitor always.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package ptw_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_driver_pkg::*;
    import ptw_monitor_pkg::*;
    import ptw_config_pkg::*;
    import ptw_item_pkg::*;

    // =========================================================================
    // ptw_agent: PTW driver, sequencer and monitor
    // =========================================================================
    class ptw_agent extends base_agent #(ptw_item, ptw_driver, ptw_monitor, ptw_config);

        `uvm_component_utils(ptw_agent)

        function new (string name = "ptw_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_agent

endpackage:ptw_agent_pkg

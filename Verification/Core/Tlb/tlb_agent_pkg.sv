// =============================================================================
// tlb_agent_pkg.sv
// -----------------------------------------------------------------------------
// TLB agent: driver and sequencer when active, monitor always.
//
// All behaviour is inherited from tb_base_pkg::base_agent.
// =============================================================================
package tlb_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_driver_pkg::*;
    import tlb_monitor_pkg::*;
    import tlb_config_pkg::*;
    import tlb_item_pkg::*;

    // =========================================================================
    // tlb_agent: TLB driver, sequencer and monitor
    // =========================================================================
    class tlb_agent extends base_agent #(tlb_item, tlb_driver, tlb_monitor, tlb_config);

        `uvm_component_utils(tlb_agent)

        function new (string name = "tlb_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_agent

endpackage:tlb_agent_pkg

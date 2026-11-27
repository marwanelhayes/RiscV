// =============================================================================
// tlb_env_pkg.sv
// -----------------------------------------------------------------------------
// TLB environment.
//
// Agent, coverage subscriber, predictor and scoreboard come from
// tb_base_pkg::base_env (monitor -> subscriber, predictor, scoreboard).
// =============================================================================
package tlb_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_agent_pkg::*;
    import tlb_scoreboard_pkg::*;
    import tlb_subscriber_pkg::*;
    import tlb_predictor_pkg::*;
    import tlb_config_pkg::*;

    // =========================================================================
    // tlb_env: TLB agent, coverage, predictor and scoreboard
    // =========================================================================
    class tlb_env extends base_env #(tlb_config, tlb_agent, tlb_scoreboard, tlb_subscriber, tlb_predictor);

        `uvm_component_utils(tlb_env)

        function new (string name = "tlb_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:tlb_env

endpackage:tlb_env_pkg

// =============================================================================
// ptw_env_pkg.sv
// -----------------------------------------------------------------------------
// PTW environment.
//
// Agent, coverage subscriber, predictor and scoreboard come from
// tb_base_pkg::base_env (monitor -> subscriber, predictor, scoreboard).
// =============================================================================
package ptw_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_agent_pkg::*;
    import ptw_scoreboard_pkg::*;
    import ptw_subscriber_pkg::*;
    import ptw_predictor_pkg::*;
    import ptw_config_pkg::*;

    // =========================================================================
    // ptw_env: PTW agent, coverage, predictor and scoreboard
    // =========================================================================
    class ptw_env extends base_env #(ptw_config, ptw_agent, ptw_scoreboard, ptw_subscriber, ptw_predictor);

        `uvm_component_utils(ptw_env)

        function new (string name = "ptw_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:ptw_env

endpackage:ptw_env_pkg

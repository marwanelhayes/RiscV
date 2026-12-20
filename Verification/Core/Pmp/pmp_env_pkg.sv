// Used by pmp_test_pkg.
package pmp_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_agent_pkg::*;
    import pmp_scoreboard_pkg::*;
    import pmp_subscriber_pkg::*;
    import pmp_predictor_pkg::*;
    import pmp_config_pkg::*;

    // Used by pmp_test_pkg.
    class pmp_env extends base_env #(pmp_config, pmp_agent, pmp_scoreboard, pmp_subscriber, pmp_predictor);

        `uvm_component_utils(pmp_env)

        // Constructs the pmp_env object and passes its name and parent to the base class.
        function new (string name = "pmp_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:pmp_env

endpackage:pmp_env_pkg

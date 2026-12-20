// Used by risc_test_pkg and writeback_test_pkg.
package writeback_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_agent_pkg::*;
    import writeback_scoreboard_pkg::*;
    import writeback_subscriber_pkg::*;
    import writeback_predictor_pkg::*;
    import writeback_config_pkg::*;

    // Used by risc_test_pkg and writeback_test_pkg.
    class writeback_env extends base_env #(writeback_config, writeback_agent, writeback_scoreboard, writeback_subscriber, writeback_predictor);

        `uvm_component_utils(writeback_env)

        // Constructs the writeback_env object and passes its name and parent to the base class.
        function new (string name = "writeback_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:writeback_env

endpackage:writeback_env_pkg

// Used by bus_test_pkg.
package bus_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_agent_pkg::*;
    import bus_scoreboard_pkg::*;
    import bus_subscriber_pkg::*;
    import bus_predictor_pkg::*;
    import bus_config_pkg::*;

    // Used by bus_test.
    class bus_env extends base_env #(bus_config, bus_agent, bus_scoreboard, bus_subscriber, bus_predictor);

        `uvm_component_utils(bus_env)

        // Constructs the bus_env.
        function new (string name = "bus_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_env

endpackage:bus_env_pkg

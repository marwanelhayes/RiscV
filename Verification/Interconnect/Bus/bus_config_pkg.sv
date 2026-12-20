// Used by bus_agent_pkg, bus_env_pkg and bus_test_pkg.
package bus_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by bus_agent, bus_env and bus_test.
    class bus_config extends base_config #(virtual bus_interface);

        `uvm_object_utils(bus_config)

        // Constructs the bus_config.
        function new (string name = "bus_config");
            super.new(name);
        endfunction:new

    endclass:bus_config

endpackage:bus_config_pkg

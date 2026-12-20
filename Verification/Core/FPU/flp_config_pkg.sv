// Used by flp_env_pkg, flp_test_pkg, execute_env_pkg and flp_agent_pkg.
package flp_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by flp_env_pkg, flp_test_pkg, execute_env_pkg and flp_agent_pkg.
    class flp_config extends base_config #(virtual flp_interface);

        `uvm_object_utils(flp_config)

        // Constructs the flp_config object with its name.
        function new (string name = "flp_config");
            super.new(name);
        endfunction:new

    endclass:flp_config

endpackage:flp_config_pkg

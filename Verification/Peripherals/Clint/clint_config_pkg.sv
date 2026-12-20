// Used by clint_agent_pkg, clint_env_pkg and clint_test_pkg.
package clint_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by clint_agent, clint_env and clint_test.
    class clint_config extends base_config #(virtual clint_interface);

        `uvm_object_utils(clint_config)

        // Constructs the clint_config.
        function new (string name = "clint_config");
            super.new(name);
        endfunction:new

    endclass:clint_config

endpackage:clint_config_pkg

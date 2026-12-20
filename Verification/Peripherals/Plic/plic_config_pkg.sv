// Used by plic_agent_pkg, plic_env_pkg and plic_test_pkg.
package plic_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by plic_env_pkg and plic_test_pkg as the config parameter.
    class plic_config extends base_config #(virtual plic_interface);

        `uvm_object_utils(plic_config)

        // Creates the config with its name.
        function new (string name = "plic_config");
            super.new(name);
        endfunction:new

    endclass:plic_config

endpackage:plic_config_pkg

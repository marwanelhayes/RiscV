// Used by csr_agent_pkg, csr_env_pkg, csr_test_pkg and execute_env_pkg.
package csr_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Instantiated in execute_env_pkg as csr_configuration.
    class csr_config extends base_config #(virtual csr_interface);

        `uvm_object_utils(csr_config)

        // Constructs the CSR configuration object with the given name.
        function new (string name = "csr_config");
            super.new(name);
        endfunction:new

    endclass:csr_config

endpackage:csr_config_pkg

// Used by execute_agent_pkg, execute_env_pkg, execute_test_pkg and risc_test_pkg.
package execute_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by execute_agent_pkg, execute_env_pkg, execute_test_pkg and risc_test_pkg.
    class execute_config extends base_config #(virtual execute_interface);

        `uvm_object_utils(execute_config)

        // Constructs the execute_config object with its name.
        function new (string name = "execute_config");
            super.new(name);
        endfunction:new

    endclass:execute_config

endpackage:execute_config_pkg

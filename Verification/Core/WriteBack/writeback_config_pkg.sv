// Used by risc_test_pkg and writeback_agent_pkg and writeback_env_pkg and writeback_test_pkg.
package writeback_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by risc_test_pkg and writeback_agent_pkg and writeback_env_pkg and writeback_test_pkg.
    class writeback_config extends base_config #(virtual writeback_interface);

        `uvm_object_utils(writeback_config)

        // Constructs the writeback_config object and passes its name to the base class.
        function new (string name = "writeback_config");
            super.new(name);
        endfunction:new

    endclass:writeback_config

endpackage:writeback_config_pkg

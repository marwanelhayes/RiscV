// Used by mem_agent_pkg, mem_env_pkg, mem_test_pkg and risc_test_pkg.
package mem_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Instantiated in risc_test_pkg as MemoryConfiguration.
    class mem_config extends base_config #(virtual mem_interface);

        `uvm_object_utils(mem_config)

        // Constructs the memory configuration with the given name.
        function new (string name = "mem_config");
            super.new(name);
        endfunction:new

    endclass:mem_config

endpackage:mem_config_pkg

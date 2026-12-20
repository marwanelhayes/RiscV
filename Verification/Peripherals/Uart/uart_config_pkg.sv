// Used by uart_agent_pkg, uart_env_pkg and uart_test_pkg.
package uart_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by uart_env_pkg and uart_test_pkg as the config parameter.
    class uart_config extends base_config #(virtual uart_interface);

        `uvm_object_utils(uart_config)

        // Creates the config with its name.
        function new (string name = "uart_config");
            super.new(name);
        endfunction:new

    endclass:uart_config

endpackage:uart_config_pkg

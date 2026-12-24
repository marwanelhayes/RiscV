// Used by soc_env_pkg and soc_test_pkg.
package soc_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by soc_env and soc_test.
    class soc_config extends base_config #(virtual soc_interface);

        `uvm_object_utils(soc_config)

        // Constructs the configuration object.
        function new (string name = "soc_config");
            super.new(name);
        endfunction:new

        bit system = $test$plusargs("IMAGE");
        int pclk_div;

    endclass:soc_config

endpackage:soc_config_pkg

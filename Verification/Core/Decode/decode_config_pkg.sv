// Used by decode_env_pkg, decode_agent_pkg, decode_test_pkg and risc_test_pkg.
package decode_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by decode_env_pkg, decode_agent_pkg, decode_test_pkg and risc_test_pkg.
    class decode_config extends base_config #(virtual decode_interface);

        `uvm_object_utils(decode_config)

        // Constructs the decode_config object with its name.
        function new (string name = "decode_config");
            super.new(name);
        endfunction:new

    endclass:decode_config

endpackage:decode_config_pkg

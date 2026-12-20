// Used by fetch_env_pkg, fetch_test_pkg, risc_test_pkg and fetch_agent_pkg.
package fetch_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by fetch_env_pkg, fetch_test_pkg, risc_test_pkg and fetch_agent_pkg.
    class fetch_config extends base_config #(virtual fetch_interface);

        `uvm_object_utils(fetch_config)

        // Constructs the fetch_config object with its name.
        function new (string name = "fetch_config");
            super.new(name);
        endfunction:new

    endclass:fetch_config

endpackage:fetch_config_pkg

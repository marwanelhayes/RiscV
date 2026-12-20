// Used by ptw_agent_pkg and ptw_env_pkg and ptw_test_pkg.
package ptw_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by ptw_agent_pkg and ptw_env_pkg and ptw_test_pkg.
    class ptw_config extends base_config #(virtual ptw_interface);

        `uvm_object_utils(ptw_config)

        // Constructs the ptw_config object and passes its name to the base class.
        function new (string name = "ptw_config");
            super.new(name);
        endfunction:new

    endclass:ptw_config

endpackage:ptw_config_pkg

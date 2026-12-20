// Used by pmp_agent_pkg and pmp_env_pkg and pmp_test_pkg.
package pmp_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by pmp_agent_pkg and pmp_env_pkg and pmp_test_pkg.
    class pmp_config extends base_config #(virtual pmp_interface);

        `uvm_object_utils(pmp_config)

        // Constructs the pmp_config object and passes its name to the base class.
        function new (string name = "pmp_config");
            super.new(name);
        endfunction:new

    endclass:pmp_config

endpackage:pmp_config_pkg

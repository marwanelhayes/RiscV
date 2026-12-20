// Used by hazard_agent_pkg and hazard_env_pkg and hazard_test_pkg and risc_test_pkg.
package hazard_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by hazard_agent_pkg and hazard_env_pkg and hazard_test_pkg and risc_test_pkg.
    class hazard_config extends base_config #(virtual hazard_interface);

        `uvm_object_utils(hazard_config)

        // Constructs the hazard_config object and passes its name to the base class.
        function new (string name = "hazard_config");
            super.new(name);
        endfunction:new

    endclass:hazard_config

endpackage:hazard_config_pkg

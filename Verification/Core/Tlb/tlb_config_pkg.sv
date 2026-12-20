// Used by tlb_agent_pkg and tlb_env_pkg and tlb_test_pkg.
package tlb_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // Used by tlb_agent_pkg and tlb_env_pkg and tlb_test_pkg.
    class tlb_config extends base_config #(virtual tlb_interface);

        `uvm_object_utils(tlb_config)

        // Constructs the tlb_config object and passes its name to the base class.
        function new (string name = "tlb_config");
            super.new(name);
        endfunction:new

    endclass:tlb_config

endpackage:tlb_config_pkg

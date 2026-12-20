// Used by pmp_top.
package pmp_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;
    import pmp_env_pkg::*;
    import pmp_seq_pkg::*;
    import pmp_config_pkg::*;

    // Used by pmp_top.
    class pmp_test extends block_test #(pmp_config, pmp_env, pmp_seq, virtual pmp_interface);

        `uvm_component_utils(pmp_test)

        // Constructs the pmp_test object and passes its name and parent to the base class.
        function new (string name = "pmp_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:pmp_test

endpackage:pmp_test_pkg

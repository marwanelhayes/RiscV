// =============================================================================
// pmp_test_pkg.sv
// -----------------------------------------------------------------------------
// PMP test: randomized boundaries and a sweep of reachable winning entries.
// =============================================================================
package pmp_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;
    import pmp_env_pkg::*;
    import pmp_seq_pkg::*;
    import pmp_config_pkg::*;

    // =========================================================================
    // pmp_test: stand-alone PMP test
    // =========================================================================
    class pmp_test extends block_test #(pmp_config, pmp_env, pmp_seq, virtual pmp_interface);

        `uvm_component_utils(pmp_test)

        function new (string name = "pmp_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:pmp_test

endpackage:pmp_test_pkg

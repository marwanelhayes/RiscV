// =============================================================================
// clint_test_pkg.sv
// -----------------------------------------------------------------------------
// CLINT test: active clint_env. First the UVM built-in register sequences run
// through the APB frontdoor (hw reset, access, bit bash), then the random
// scenarios of clint_seq. mtime is excluded from the reset compare and the bit
// bash by the card (see clint_reg_block_pkg).
//
// Configuration, environment, main sequence and objection handling come from
// tb_base_pkg::block_test.
// =============================================================================
package clint_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_env_pkg::*;
    import clint_seq_pkg::*;
    import clint_config_pkg::*;

    // =========================================================================
    // clint_test: stand-alone CLINT test
    // =========================================================================
    class clint_test extends block_test #(clint_config, clint_env, clint_seq, virtual clint_interface);

        `uvm_component_utils(clint_test)

        function new (string name = "clint_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        virtual task pre_main ();
            uvm_reg_hw_reset_seq  hw_reset = uvm_reg_hw_reset_seq::type_id::create("hw_reset");
            uvm_reg_access_seq    access   = uvm_reg_access_seq::type_id::create("access");
            uvm_reg_bit_bash_seq  bit_bash = uvm_reg_bit_bash_seq::type_id::create("bit_bash");
            hw_reset.model = env.reg_model;
            hw_reset.start(null);
            access.model = env.reg_model;
            access.start(null);
            bit_bash.model = env.reg_model;
            bit_bash.start(null);
            main_sequence.vif = configuration.vif;
        endtask:pre_main

        virtual task post_main ();
            configuration.vif.idle();
        endtask:post_main

    endclass:clint_test

endpackage:clint_test_pkg

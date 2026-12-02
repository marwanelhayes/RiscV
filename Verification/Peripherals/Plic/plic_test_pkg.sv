// =============================================================================
// plic_test_pkg.sv
// -----------------------------------------------------------------------------
// PLIC test: active plic_env driven by plic_seq (directed rules, then random).
//
// Configuration, environment, main sequence and objection handling come from
// tb_base_pkg::block_test. The RAL built-in sequences run frontdoor through the
// APB adapter: uvm_reg_hw_reset_seq before the main sequence (DUT just out of
// reset), then after a DUT reset and a model reset uvm_reg_bit_bash_seq and
// uvm_reg_access_seq. Volatile registers are excluded in plic_reg_block_pkg.
// =============================================================================
package plic_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_env_pkg::*;
    import plic_seq_pkg::*;
    import plic_config_pkg::*;

    // =========================================================================
    // plic_test: stand-alone PLIC test
    // =========================================================================
    class plic_test extends block_test #(plic_config, plic_env, plic_seq, virtual plic_interface);

        `uvm_component_utils(plic_test)

        function new (string name = "plic_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        virtual task pre_main ();
            uvm_reg_hw_reset_seq hw_reset = uvm_reg_hw_reset_seq::type_id::create("hw_reset");
            hw_reset.model = env.reg_model;
            hw_reset.start(env.agent.seq);
        endtask:pre_main

        virtual task post_main ();
            plic_reset_seq      reset_seq = plic_reset_seq::type_id::create("reset_seq");
            uvm_reg_bit_bash_seq bit_bash = uvm_reg_bit_bash_seq::type_id::create("bit_bash");
            uvm_reg_access_seq   access   = uvm_reg_access_seq::type_id::create("access");
            reset_seq.start(env.agent.seq);
            env.reg_model.reset();
            bit_bash.model = env.reg_model;
            bit_bash.start(env.agent.seq);
            access.model = env.reg_model;
            access.start(env.agent.seq);
        endtask:post_main

    endclass:plic_test

endpackage:plic_test_pkg

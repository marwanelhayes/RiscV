// Used by plic_top.
package plic_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_env_pkg::*;
    import plic_seq_pkg::*;
    import plic_config_pkg::*;

    // Used by plic_top via run_test.
    class plic_test extends block_test #(plic_config, plic_env, plic_vseq, virtual plic_interface);

        `uvm_component_utils(plic_test)

        // Creates the test with its UVM name and parent.
        function new (string name = "plic_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        // Runs the register hardware reset sequence before the main phase.
        virtual task pre_main ();
            uvm_reg_hw_reset_seq hw_reset = uvm_reg_hw_reset_seq::type_id::create("hw_reset");
            hw_reset.model = env.reg_model;
            hw_reset.start(null);
            `uvm_info("DIRECTED", "DIRECTED plic_reset_values", UVM_LOW)
        endtask:pre_main

        // Runs the directed sequence, the reset sequence and the built-in register sequences.
        virtual task post_main ();
            plic_directed_vseq   directed  = plic_directed_vseq::type_id::create("directed");
            uvm_reg_bit_bash_seq bit_bash = uvm_reg_bit_bash_seq::type_id::create("bit_bash");
            uvm_reg_access_seq   access   = uvm_reg_access_seq::type_id::create("access");
            directed.start(env.vsqr);
            directed.reset(1);
            env.reg_model.reset();
            bit_bash.model = env.reg_model;
            bit_bash.start(null);
            `uvm_info("DIRECTED", "DIRECTED plic_bit_bash", UVM_LOW)
            access.model = env.reg_model;
            access.start(null);
        endtask:post_main

    endclass:plic_test

endpackage:plic_test_pkg

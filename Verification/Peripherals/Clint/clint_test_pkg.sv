// Used by clint_top.
package clint_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_env_pkg::*;
    import clint_seq_pkg::*;
    import clint_config_pkg::*;

    // Used by clint_top via run_test.
    class clint_test extends block_test #(clint_config, clint_env, clint_vseq, virtual clint_interface);

        `uvm_component_utils(clint_test)

        // Constructs the test component.
        function new (string name = "clint_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        // Runs the register reset, access and bit-bash sequences and connects the interface to the main sequence.
        virtual task pre_main ();
            uvm_reg_hw_reset_seq  hw_reset = uvm_reg_hw_reset_seq::type_id::create("hw_reset");
            uvm_reg_access_seq    access   = uvm_reg_access_seq::type_id::create("access");
            uvm_reg_bit_bash_seq  bit_bash = uvm_reg_bit_bash_seq::type_id::create("bit_bash");
            hw_reset.model = env.reg_model;
            hw_reset.start(null);
            `uvm_info("DIRECTED", "DIRECTED clint_reset_values", UVM_LOW)
            access.model = env.reg_model;
            access.start(null);
            bit_bash.model = env.reg_model;
            bit_bash.start(null);
            main_sequence.vif = configuration.vif;
        endtask:pre_main

        // Runs the directed sequence after the main sequence.
        virtual task post_main ();
            clint_directed_vseq directed = clint_directed_vseq::type_id::create("directed");
            directed.vif = configuration.vif;
            directed.start(env.vsqr);
        endtask:post_main

    endclass:clint_test

endpackage:clint_test_pkg

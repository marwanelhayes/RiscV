// Used by csr_top.
package csr_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import csr_block_env_pkg::*;
    import csr_seq_pkg::*;
    import csr_config_pkg::*;

    // Used by csr_top through run_test.
    class csr_test extends block_test #(csr_config, csr_block_env, csr_vseq, virtual csr_interface);

        `uvm_component_utils(csr_test)

        // Constructs the CSR test with the given name and parent.
        function new (string name = "csr_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Runs the directed sequence and the final register-reference sweep after the main sequence.
        virtual task post_main ();
            csr_directed_vseq directed;
            directed = csr_directed_vseq::type_id::create("directed");
            directed.start(env.main_sqr);
            env.reg_checker.do_final_sweep();
        endtask:post_main

    endclass:csr_test

endpackage:csr_test_pkg

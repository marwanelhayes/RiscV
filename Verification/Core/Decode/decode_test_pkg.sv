// Used by decode_top.
package decode_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_env_pkg::*;
    import decode_seq_pkg::*;
    import decode_config_pkg::*;

    // Used by decode_top.
    class decode_test extends block_test #(decode_config, decode_env, decode_seq, virtual decode_interface);

        `uvm_component_utils(decode_test)

        // Constructs the decode_test component with its name and parent.
        function new (string name = "decode_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Runs the directed words and the final register sweep after the main phase.
        virtual task post_main ();
            decode_directed_seq directed;
            directed = decode_directed_seq::type_id::create("directed");
            directed.start(env.agent.seq);
            env.reg_checker.do_final_sweep();
        endtask:post_main

    endclass:decode_test

endpackage:decode_test_pkg

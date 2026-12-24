// Used by ptw_top.
package ptw_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_env_pkg::*;
    import ptw_seq_pkg::*;
    import ptw_config_pkg::*;

    // Used by ptw_top.
    class ptw_test extends block_test #(ptw_config, ptw_env, ptw_seq, virtual ptw_interface);

        `uvm_component_utils(ptw_test)

        // Constructs the ptw_test object and passes its name and parent to the base class.
        function new (string name = "ptw_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Runs the directed walks after the main sequence.
        virtual task post_main ();
            ptw_directed_seq directed;
            directed = ptw_directed_seq::type_id::create("directed");
            directed.start(env.agent.seq);
        endtask:post_main

    endclass:ptw_test

endpackage:ptw_test_pkg

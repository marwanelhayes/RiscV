// Used by execute_top.
package execute_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import execute_env_pkg::*;
    import execute_seq_pkg::*;
    import execute_config_pkg::*;

    // Used by execute_top.
    class execute_test extends block_test #(execute_config, execute_env, execute_seq, virtual execute_interface);

        `uvm_component_utils(execute_test)

        // Constructs the execute_test component with its name and parent.
        function new (string name = "execute_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Runs the directed groups after the random sequence.
        virtual task post_main ();
            execute_directed_seq directed;
            directed = execute_directed_seq::type_id::create("directed");
            directed.start(env.agent.seq);
        endtask:post_main

    endclass:execute_test

endpackage:execute_test_pkg

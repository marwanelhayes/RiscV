// Used by fetch_top.
package fetch_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import fetch_env_pkg::*;
    import fetch_seq_pkg::*;
    import fetch_config_pkg::*;

    // Used by fetch_top.
    class fetch_test extends block_test #(fetch_config, fetch_env, fetch_seq, virtual fetch_interface);

        `uvm_component_utils(fetch_test)

        // Constructs the fetch_test component with its name and parent.
        function new (string name = "fetch_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Checks the program image in memory before the main phase.
        virtual task pre_main ();
            env.mem_checker.check_image();
        endtask:pre_main

    endclass:fetch_test

endpackage:fetch_test_pkg

// Used by fetch_top.
package fetch_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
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

        // Runs the directed groups after the random sequence.
        virtual task post_main ();
            fetch_directed_seq directed;
            directed     = fetch_directed_seq::type_id::create("directed");
            directed.vif = configuration.vif;
            directed.rom = env.fetch_regs.instruction_memory;
            if (!uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
                    CACHE_AXI_SIZE))::get(env.predictor, "", "I_AXI", directed.bus))
                `uvm_fatal(get_type_name(), "Couldn't receive the instruction AXI interface")
            if (!uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
                    CACHE_AXI_SIZE))::get(null, "", "W_AXI", directed.wr))
                `uvm_fatal(get_type_name(), "Cannot get the instruction memory write interface")
            directed.start(env.agent.seq);
        endtask:post_main

    endclass:fetch_test

endpackage:fetch_test_pkg

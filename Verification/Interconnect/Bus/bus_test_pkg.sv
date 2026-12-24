// Used by bus_top.
package bus_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_env_pkg::*;
    import bus_seq_pkg::*;
    import bus_config_pkg::*;

    // Used by bus_top as the default UVM test.
    class bus_test extends block_test #(bus_config, bus_env, bus_vseq, virtual bus_interface);

        `uvm_component_utils(bus_test)

        // Constructs the bus_test.
        function new (string name = "bus_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Waits for the end of the decoder probe of the top and gives the main sequence its interface.
        virtual task pre_main ();
            wait (configuration.vif.ProbeDone);
            main_sequence.vif = configuration.vif;
        endtask:pre_main

        // Runs the directed groups after the main sequence.
        virtual task post_main ();
            bus_directed_vseq directed;
            directed = bus_directed_vseq::type_id::create("directed");
            directed.vif = configuration.vif;
            directed.start(env.vsqr);
        endtask:post_main

    endclass:bus_test

endpackage:bus_test_pkg

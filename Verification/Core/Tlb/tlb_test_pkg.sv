// Used by tlb_top.
package tlb_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;
    import tlb_env_pkg::*;
    import tlb_seq_pkg::*;
    import tlb_config_pkg::*;

    // Used by tlb_top.
    class tlb_test extends block_test #(tlb_config, tlb_env, tlb_seq, virtual tlb_interface);

        `uvm_component_utils(tlb_test)

        // Constructs the tlb_test object and passes its name and parent to the base class.
        function new (string name = "tlb_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        tlb_fill_seq fill_sequence;

        // Creates the fill sequence for the test.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            fill_sequence = tlb_fill_seq::type_id::create("fill_sequence",this);
        endfunction:build_phase

        // Runs the fill sequence on the agent sequencer.
        virtual task post_main ();
            fill_sequence.start(env.agent.seq);
        endtask:post_main

    endclass:tlb_test

endpackage:tlb_test_pkg

// Used by hazard_top.
package hazard_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import hazard_env_pkg::*;
    import hazard_seq_pkg::*;
    import hazard_config_pkg::*;

    // Used by hazard_top.
    class hazard_test extends block_test #(hazard_config, hazard_env, hazard_seq, virtual hazard_interface);

        `uvm_component_utils(hazard_test)

        // Constructs the hazard_test object and passes its name and parent to the base class.
        function new (string name = "hazard_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        hazard_directed_seq directed_sequence;
        hazard_boundary_seq boundary_sequence;

        // Creates the directed sequences for the test.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            directed_sequence = hazard_directed_seq::type_id::create("directed_sequence",this);
            boundary_sequence = hazard_boundary_seq::type_id::create("boundary_sequence",this);
        endfunction:build_phase

        // Runs the directed sequences on the agent sequencer.
        virtual task post_main ();
            directed_sequence.start(env.agent.seq);
            boundary_sequence.start(env.agent.seq);
        endtask:post_main

    endclass:hazard_test

endpackage:hazard_test_pkg

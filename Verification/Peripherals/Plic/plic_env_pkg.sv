// Used by plic_test_pkg.
package plic_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import apb_reg_adapter_pkg::*;
    import plic_item_pkg::*;
    import plic_agent_pkg::*;
    import plic_scoreboard_pkg::*;
    import plic_subscriber_pkg::*;
    import plic_predictor_pkg::*;
    import plic_config_pkg::*;
    import plic_reg_block_pkg::*;

    // Used by plic_test_pkg as the env parameter of plic_test.
    class plic_env extends base_env #(plic_config, plic_agent, plic_scoreboard, plic_subscriber, plic_predictor);

        `uvm_component_utils(plic_env)

        // Creates the env with its UVM name and parent.
        function new (string name = "plic_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        plic_reg_block                    reg_model;
        apb_reg_adapter #(plic_item)      adapter;

        // Builds the register model and its frontdoor adapter.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            reg_model = plic_reg_block::type_id::create("plic_reg_block");
            reg_model.build();
            adapter = apb_reg_adapter #(plic_item)::type_id::create("adapter");
        endfunction:build_phase

        // Connects the register model to the sequencer and enables auto-prediction.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            reg_model.default_map.set_sequencer(agent.seq, adapter);
            reg_model.default_map.set_auto_predict(1);
        endfunction:connect_phase

    endclass:plic_env

endpackage:plic_env_pkg

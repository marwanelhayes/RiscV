// Used by clint_test_pkg.
package clint_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import periph_env_pkg::*;
    import clint_item_pkg::*;
    import clint_monitor_pkg::*;
    import clint_seq_pkg::*;
    import clint_scoreboard_pkg::*;
    import clint_subscriber_pkg::*;
    import clint_predictor_pkg::*;
    import clint_config_pkg::*;
    import clint_reg_block_pkg::*;

    // Used by clint_test as the environment.
    class clint_env extends periph_env #(clint_config, clint_monitor, clint_scoreboard, clint_subscriber, clint_predictor);

        `uvm_component_utils(clint_env)

        // Constructs the environment component.
        function new (string name = "clint_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        clint_reg_block   reg_model;
        clint_vsequencer clint_vsqr;

        // Builds the register model and its adapter.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(configuration.enable == UVM_ACTIVE)
            begin
                clint_vsqr = clint_vsequencer::type_id::create("clint_vsqr", this);
                vsqr = clint_vsqr;
                reg_model = clint_reg_block::type_id::create("reg_model");
                reg_model.build();
                reg_model.lock_model();
            end
        endfunction:build_phase

        // Connects the register model map to the agent sequencer and enables auto prediction.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            if(configuration.enable == UVM_ACTIVE)
            begin
                clint_vsqr.clk_sqr = clk.seq;
                clint_vsqr.apb_sqr = apb.seq;
                reg_model.default_map.set_sequencer(apb.seq, adapter);
                reg_model.default_map.set_auto_predict(1);
            end
        endfunction:connect_phase

    endclass:clint_env

endpackage:clint_env_pkg

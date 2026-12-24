// Used by plic_test_pkg.
package plic_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import periph_env_pkg::*;
    import plic_item_pkg::*;
    import plic_monitor_pkg::*;
    import plic_seq_pkg::*;
    import irq_agent_pkg::*;
    import plic_scoreboard_pkg::*;
    import plic_subscriber_pkg::*;
    import plic_predictor_pkg::*;
    import plic_config_pkg::*;
    import plic_reg_block_pkg::*;

    // Used by plic_test_pkg as the env parameter of plic_test.
    class plic_env extends periph_env #(plic_config, plic_monitor, plic_scoreboard, plic_subscriber, plic_predictor);

        `uvm_component_utils(plic_env)

        // Creates the env with its UVM name and parent.
        function new (string name = "plic_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        plic_reg_block  reg_model;
        plic_vsequencer plic_vsqr;
        irq_config      irq_cfg;
        irq_agent       irq;

        // Builds the register model and its frontdoor adapter.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            irq_cfg = irq_config::type_id::create("irq_cfg");
            irq_cfg.load(this, "IRQ_INTF", configuration.enable);
            uvm_config_db #(irq_config)::set(this, "irq", "CONFG", irq_cfg);
            irq = irq_agent::type_id::create("irq", this);
            if(configuration.enable == UVM_ACTIVE)
            begin
                plic_vsqr = plic_vsequencer::type_id::create("plic_vsqr", this);
                vsqr = plic_vsqr;
                reg_model = plic_reg_block::type_id::create("reg_model");
                reg_model.build();
            end
        endfunction:build_phase

        // Connects the register model to the sequencer and enables auto-prediction.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            if(configuration.enable == UVM_ACTIVE)
            begin
                plic_vsqr.clk_sqr = clk.seq;
                plic_vsqr.apb_sqr = apb.seq;
                plic_vsqr.irq_sqr = irq.seq;
                reg_model.default_map.set_sequencer(apb.seq, adapter);
                reg_model.default_map.set_auto_predict(1);
            end
        endfunction:connect_phase

    endclass:plic_env

endpackage:plic_env_pkg

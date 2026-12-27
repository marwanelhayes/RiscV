// Used by ddr5_test_pkg.
package ddr5_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import axi_agent_pkg::*;
    import apb_agent_pkg::*;
    import clock_agent_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_agent_pkg::*;
    import ddr5_vsequencer_pkg::*;
    import ddr5_predictor_pkg::*;
    import ddr5_scoreboard_pkg::*;
    import ddr5_subscriber_pkg::*;

    // Used by ddr5_test as the environment: one AXI, APB and clock agent and the passive port agent.
    class ddr5_env extends base_env #(ddr5_config, ddr5_tap, ddr5_scoreboard, ddr5_subscriber, ddr5_predictor);

        `uvm_component_utils(ddr5_env)

        // Constructs the environment.
        function new (string name = "ddr5_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        axi_config      axi_cfg;
        apb_config      apb_cfg;
        clock_config    clk_cfg;
        axi_agent       axi;
        apb_agent       apb;
        clock_agent     clk;
        ddr5_vsequencer vsqr;

        // Creates the three active agents with their configurations and the virtual sequencer.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            axi_cfg = axi_config::type_id::create("axi_cfg");
            axi_cfg.load(this, "AXI_INTF", UVM_ACTIVE);
            uvm_config_db #(axi_config)::set(this, "axi", "CONFG", axi_cfg);
            apb_cfg = apb_config::type_id::create("apb_cfg");
            apb_cfg.load(this, "APB_INTF", UVM_ACTIVE);
            uvm_config_db #(apb_config)::set(this, "apb", "CONFG", apb_cfg);
            clk_cfg = clock_config::type_id::create("clk_cfg");
            clk_cfg.load(this, "CLK_INTF", UVM_ACTIVE);
            uvm_config_db #(clock_config)::set(this, "clk", "CONFG", clk_cfg);
            axi = axi_agent::type_id::create("axi", this);
            apb = apb_agent::type_id::create("apb", this);
            clk = clock_agent::type_id::create("clk", this);
            vsqr = ddr5_vsequencer::type_id::create("vsqr", this);
        endfunction:build_phase

        // Connects the sequencers, the AXI and APB monitors and the shared models.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            vsqr.clk_sqr = clk.seq;
            vsqr.axi_sqr = axi.seq;
            vsqr.apb_sqr = apb.seq;
            vsqr.axi_vif = axi_cfg.vif;
            vsqr.phy_vif = configuration.vif;
            sub.axi_vif = axi_cfg.vif;
            sub.apb_vif = apb_cfg.vif;
            sub.phy_vif = configuration.vif;
            axi.mon.mon_port.connect(predictor.axi_imp);
            axi.mon.mon_port.connect(sub.axi_imp);
            apb.mon.mon_port.connect(predictor.apb_imp);
            apb.mon.mon_port.connect(sub.apb_imp);
            scoreboard.regs = predictor.regs;
            scoreboard.mem = predictor.mem;
        endfunction:connect_phase

    endclass:ddr5_env

endpackage:ddr5_env_pkg

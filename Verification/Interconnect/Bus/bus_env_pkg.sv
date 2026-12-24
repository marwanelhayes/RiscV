// Used by bus_test_pkg.
package bus_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clock_agent_pkg::*;
    import axi_agent_pkg::*;
    import apb_agent_pkg::*;
    import bus_monitor_pkg::*;
    import bus_seq_pkg::*;
    import bus_scoreboard_pkg::*;
    import bus_subscriber_pkg::*;
    import bus_predictor_pkg::*;
    import bus_config_pkg::*;

    // Used by bus_test.
    class bus_env extends base_env #(bus_config, base_tap #(bus_monitor, bus_config), bus_scoreboard, bus_subscriber, bus_predictor);

        `uvm_component_utils(bus_env)

        // Constructs the bus_env.
        function new (string name = "bus_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        localparam int PORTS = 4;

        bus_vsequencer vsqr;
        clock_config   clk_config;
        clock_agent    clk;
        axi_config     mgr_config;
        axi_agent      mgr;
        apb_config     port_config [PORTS];
        apb_agent      port [PORTS];

        // Builds the active clock and AXI agents and a passive APB agent on every device port.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            vsqr = bus_vsequencer::type_id::create("vsqr", this);
            clk_config = clock_config::type_id::create("clk_config");
            clk_config.load(this, "CLK_INTF", UVM_ACTIVE);
            uvm_config_db #(clock_config)::set(this, "clk", "CONFG", clk_config);
            clk = clock_agent::type_id::create("clk", this);
            mgr_config = axi_config::type_id::create("mgr_config");
            mgr_config.load(this, "AXI_INTF", UVM_ACTIVE);
            uvm_config_db #(axi_config)::set(this, "mgr", "CONFG", mgr_config);
            mgr = axi_agent::type_id::create("mgr", this);
            foreach (port[i])
            begin
                port_config[i] = apb_config::type_id::create($sformatf("port_config%0d", i));
                port_config[i].load(this, $sformatf("APB%0d_INTF", i), UVM_PASSIVE);
                uvm_config_db #(apb_config)::set(this, $sformatf("port%0d", i), "CONFG", port_config[i]);
                port[i] = apb_agent::type_id::create($sformatf("port%0d", i), this);
            end
        endfunction:build_phase

        // Connects the virtual sequencer.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            vsqr.clk_sqr = clk.seq;
            vsqr.axi_sqr = mgr.seq;
            main_sqr = vsqr;
        endfunction:connect_phase

    endclass:bus_env

endpackage:bus_env_pkg

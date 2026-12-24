// Used by soc_test_pkg.
package soc_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clock_agent_pkg::*;
    import irq_agent_pkg::*;
    import uart_line_agent_pkg::*;
    import axi_agent_pkg::*;
    import axi_slave_agent_pkg::*;
    import clint_config_pkg::*;
    import clint_env_pkg::*;
    import plic_config_pkg::*;
    import plic_env_pkg::*;
    import uart_config_pkg::*;
    import uart_env_pkg::*;
    import soc_config_pkg::*;
    import soc_monitor_pkg::*;
    import soc_predictor_pkg::*;
    import soc_scoreboard_pkg::*;
    import soc_subscriber_pkg::*;
    import soc_console_pkg::*;
    import soc_seq_pkg::*;

    // Used by soc_test: the active agents at the pins and the device environments, passive, inside the chip.
    class soc_env extends base_env #(soc_config, base_tap #(soc_monitor, soc_config), soc_scoreboard, soc_subscriber, soc_predictor);

        `uvm_component_utils(soc_env)

        // Constructs the environment component.
        function new (string name = "soc_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        clock_config     clk_config;
        clock_agent      clk;
        uart_line_config line_cfg;
        uart_line_agent  line;
        axi_slave_config mem_config;
        axi_slave_agent  mem;
        axi_config       dram_config;
        axi_agent        dram;
        irq_config       core_irq_config;
        irq_agent        core_irq;
        clint_config     clint_cfg;
        clint_env        clint;
        plic_config      plic_cfg;
        plic_env         plic;
        uart_config      uart_cfg;
        uart_env         uart;
        soc_console      console;
        soc_vsequencer   vsqr;

        // Builds the agents, the console and, except in a system run, the device environments.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            configuration.vif.enable = !configuration.system;
            sub.pclk_div = configuration.pclk_div;

            clk_config = clock_config::type_id::create("clk_config");
            clk_config.load(this, "CLK_INTF", UVM_ACTIVE);
            uvm_config_db #(clock_config)::set(this, "clk", "CONFG", clk_config);
            clk = clock_agent::type_id::create("clk", this);

            line_cfg = uart_line_config::type_id::create("line_cfg");
            line_cfg.load(this, "LINE_INTF", UVM_ACTIVE);
            uvm_config_db #(uart_line_config)::set(this, "line", "CONFG", line_cfg);
            line = uart_line_agent::type_id::create("line", this);

            mem_config = axi_slave_config::type_id::create("mem_config");
            mem_config.load(this, "MEM_INTF", UVM_ACTIVE);
            uvm_config_db #(axi_slave_config)::set(this, "mem", "CONFG", mem_config);
            mem = axi_slave_agent::type_id::create("mem", this);

            dram_config = axi_config::type_id::create("dram_config");
            dram_config.load(this, "DRAM_INTF", UVM_PASSIVE);
            dram_config.vif.enable = !configuration.system;

            console = soc_console::type_id::create("console", this);
            console.system = configuration.system;
            vsqr = soc_vsequencer::type_id::create("vsqr", this);

            if(!configuration.system)
                build_devices();
        endfunction:build_phase

        // Builds the passive environments of the CLINT, the PLIC and the UART, and the monitors of the memory port and the four core lines.
        function void build_devices ();
            uvm_config_db #(axi_config)::set(this, "dram", "CONFG", dram_config);
            dram = axi_agent::type_id::create("dram", this);

            core_irq_config = irq_config::type_id::create("core_irq_config");
            core_irq_config.load(this, "CORE_IRQ_INTF", UVM_PASSIVE);
            uvm_config_db #(irq_config)::set(this, "core_irq", "CONFG", core_irq_config);
            core_irq = irq_agent::type_id::create("core_irq", this);

            clint_cfg = clint_config::type_id::create("clint_cfg");
            clint_cfg.load(this, "CLINT_INTF", UVM_PASSIVE);
            uvm_config_db #(clint_config)::set(this, "clint", "CONFG", clint_cfg);
            clint = clint_env::type_id::create("clint", this);

            plic_cfg = plic_config::type_id::create("plic_cfg");
            plic_cfg.load(this, "PLIC_INTF", UVM_PASSIVE);
            uvm_config_db #(plic_config)::set(this, "plic", "CONFG", plic_cfg);
            plic = plic_env::type_id::create("plic", this);

            uart_cfg = uart_config::type_id::create("uart_cfg");
            uart_cfg.load(this, "UART_INTF", UVM_PASSIVE);
            uvm_config_db #(uart_config)::set(this, "uart", "CONFG", uart_cfg);
            uart = uart_env::type_id::create("uart", this);
        endfunction:build_devices

        // Connects the console, the virtual sequencer and the device models to the predictor of the chip.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            main_sqr = vsqr;
            vsqr.clk_sqr = clk.seq;
            vsqr.line_sqr = line.seq;
            vsqr.mem_sqr = mem.seq;
            vsqr.console = console;
            line.mon.mon_port.connect(console.analysis_export);
            if(!configuration.system)
            begin
                clint.predictor.exp_port.connect(predictor.clint_imp);
                plic.predictor.exp_port.connect(predictor.plic_imp);
                uart.predictor.exp_port.connect(predictor.uart_imp);
            end
        endfunction:connect_phase

    endclass:soc_env

endpackage:soc_env_pkg

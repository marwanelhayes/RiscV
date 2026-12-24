// Used by clint_env_pkg, plic_env_pkg and uart_env_pkg.
package periph_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clock_agent_pkg::*;
    import apb_agent_pkg::*;
    import apb_reg_adapter_pkg::*;
    import base_vseq_pkg::*;

    // Used by clint_env, plic_env and uart_env as the base class: the clock and APB agents around a passive block tap.
    class periph_env #(type CFG, type MON, type SB, type SUB, type PRED) extends base_env #(CFG, base_tap #(MON, CFG), SB, SUB, PRED);

        `uvm_component_param_utils(periph_env #(CFG, MON, SB, SUB, PRED))

        // Constructs the environment under the given parent.
        function new (string name = "periph_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        clock_config    clk_config;
        clock_agent     clk;
        apb_config      bus_config;
        apb_agent       apb;
        apb_reg_adapter adapter;
        base_vsequencer vsqr;

        // Builds the APB agent in the mode of the environment and, when active, the clock agent and the register adapter.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            bus_config = apb_config::type_id::create("bus_config");
            bus_config.load(this, "APB_INTF", configuration.enable);
            uvm_config_db #(apb_config)::set(this, "apb", "CONFG", bus_config);
            apb = apb_agent::type_id::create("apb", this);
            if(configuration.enable == UVM_ACTIVE)
            begin
                clk_config = clock_config::type_id::create("clk_config");
                clk_config.load(this, "CLK_INTF", UVM_ACTIVE);
                uvm_config_db #(clock_config)::set(this, "clk", "CONFG", clk_config);
                clk = clock_agent::type_id::create("clk", this);
                adapter = apb_reg_adapter::type_id::create("adapter");
            end
        endfunction:build_phase

        // Runs the main sequence on the virtual sequencer that the derived environment built.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            main_sqr = vsqr;
        endfunction:connect_phase

    endclass:periph_env

endpackage:periph_env_pkg

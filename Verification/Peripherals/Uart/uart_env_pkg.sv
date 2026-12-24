// Used by uart_test_pkg.
package uart_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import periph_env_pkg::*;
    import uart_item_pkg::*;
    import uart_monitor_pkg::*;
    import uart_seq_pkg::*;
    import uart_line_agent_pkg::*;
    import uart_scoreboard_pkg::*;
    import uart_subscriber_pkg::*;
    import uart_predictor_pkg::*;
    import uart_config_pkg::*;
    import uart_ral_pkg::*;

    // Used by uart_test_pkg as the env parameter of uart_test.
    class uart_env extends periph_env #(uart_config, uart_monitor, uart_scoreboard, uart_subscriber, uart_predictor);

        `uvm_component_utils(uart_env)

        // Creates the env with its UVM name and parent.
        function new (string name = "uart_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uart_reg_block   regmodel;
        uart_vsequencer  uart_vsqr;
        uart_line_config line_cfg;
        uart_line_agent  line;

        // Creates the register model and its adapter, and disables bit-bash and reset tests on volatile and write-only registers.
        virtual function void build_phase (uvm_phase phase);
            uart_byte_reg volatile_regs[4];
            uart_byte_reg wo_regs[2];
            super.build_phase(phase);
            line_cfg = uart_line_config::type_id::create("line_cfg");
            line_cfg.load(this, "LINE_INTF", configuration.enable);
            uvm_config_db #(uart_line_config)::set(this, "line", "CONFG", line_cfg);
            line = uart_line_agent::type_id::create("line", this);
            if(configuration.enable == UVM_ACTIVE)
            begin
                uart_vsqr = uart_vsequencer::type_id::create("uart_vsqr", this);
                vsqr = uart_vsqr;
                regmodel = uart_reg_block::type_id::create("regmodel");
                regmodel.build();
                regmodel.lock_model();
                volatile_regs = '{regmodel.rbr, regmodel.iir, regmodel.lsr, regmodel.msr};
                wo_regs = '{regmodel.thr, regmodel.fcr};
                foreach(volatile_regs[i])
                begin
                    uvm_resource_db #(bit)::set({"REG::", volatile_regs[i].get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
                    uvm_resource_db #(bit)::set({"REG::", volatile_regs[i].get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
                end
                foreach(wo_regs[i])
                begin
                    uvm_resource_db #(bit)::set({"REG::", wo_regs[i].get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
                    uvm_resource_db #(bit)::set({"REG::", wo_regs[i].get_full_name()}, "NO_REG_ACCESS_TEST", 1, this);
                end
            end
        endfunction:build_phase

        // Assigns the predictor to every register and sets the sequencer on both register maps.
        virtual function void connect_phase (uvm_phase phase);
            uart_byte_reg all_regs[12];
            super.connect_phase(phase);
            scoreboard.drained = (configuration.enable == UVM_ACTIVE);
            if(configuration.enable == UVM_ACTIVE)
            begin
                uart_vsqr.clk_sqr = clk.seq;
                uart_vsqr.apb_sqr = apb.seq;
                uart_vsqr.line_sqr = line.seq;
                all_regs = '{regmodel.thr, regmodel.rbr, regmodel.ier, regmodel.fcr, regmodel.iir, regmodel.lcr,
                             regmodel.mcr, regmodel.lsr, regmodel.msr, regmodel.scr, regmodel.dll, regmodel.dlm};
                foreach(all_regs[i])
                begin
                    all_regs[i].pred = predictor;
                    all_regs[i].vif  = configuration.vif;
                end
                regmodel.default_map.set_sequencer(apb.seq, adapter);
                regmodel.dlab_map.set_sequencer(apb.seq, adapter);
                regmodel.default_map.set_auto_predict(1);
                regmodel.dlab_map.set_auto_predict(1);
            end
        endfunction:connect_phase

    endclass:uart_env

endpackage:uart_env_pkg

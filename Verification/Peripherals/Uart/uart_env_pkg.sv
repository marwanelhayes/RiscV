// Used by uart_test_pkg.
package uart_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import apb_reg_adapter_pkg::*;
    import uart_item_pkg::*;
    import uart_agent_pkg::*;
    import uart_scoreboard_pkg::*;
    import uart_subscriber_pkg::*;
    import uart_predictor_pkg::*;
    import uart_config_pkg::*;
    import uart_ral_pkg::*;

    // Used by uart_test_pkg as the env parameter of uart_test.
    class uart_env extends base_env #(uart_config, uart_agent, uart_scoreboard, uart_subscriber, uart_predictor);

        `uvm_component_utils(uart_env)

        // Creates the env with its UVM name and parent.
        function new (string name = "uart_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uart_reg_block                regmodel;
        apb_reg_adapter #(uart_item)  adapter;

        // Creates the register model and its adapter, and disables bit-bash and reset tests on volatile and write-only registers.
        virtual function void build_phase (uvm_phase phase);
            uart_byte_reg volatile_regs[4];
            uart_byte_reg wo_regs[2];
            super.build_phase(phase);
            regmodel = uart_reg_block::type_id::create("uart_regs");
            regmodel.build();
            regmodel.lock_model();
            adapter = apb_reg_adapter #(uart_item)::type_id::create("adapter");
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
        endfunction:build_phase

        // Assigns the predictor to every register and sets the sequencer on both register maps.
        virtual function void connect_phase (uvm_phase phase);
            uart_byte_reg all_regs[12];
            super.connect_phase(phase);
            all_regs = '{regmodel.thr, regmodel.rbr, regmodel.ier, regmodel.fcr, regmodel.iir, regmodel.lcr,
                         regmodel.mcr, regmodel.lsr, regmodel.msr, regmodel.scr, regmodel.dll, regmodel.dlm};
            foreach(all_regs[i])
                all_regs[i].pred = predictor;
            regmodel.default_map.set_sequencer(agent.seq, adapter);
            regmodel.dlab_map.set_sequencer(agent.seq, adapter);
            regmodel.default_map.set_auto_predict(1);
            regmodel.dlab_map.set_auto_predict(1);
        endfunction:connect_phase

    endclass:uart_env

endpackage:uart_env_pkg

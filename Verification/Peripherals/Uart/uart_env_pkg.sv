// =============================================================================
// uart_env_pkg.sv
// -----------------------------------------------------------------------------
// UART environment.
//
// Agent, coverage subscriber, predictor and scoreboard come from
// tb_base_pkg::base_env (monitor -> subscriber, predictor, scoreboard).
//
// Adds the register model (uart_ral_pkg) and the frontdoor adapter
// (apb_reg_adapter_pkg): RAL accesses become uart_items on the agent sequencer,
// so they take the same driver, monitor, predictor and scoreboard path as the
// random traffic. auto_predict keeps the mirror of the RAL's own accesses.
//
// Exclusions by the card (B7, W3 "Unit envs", registers volatile by spec): RBR,
// IIR, LSR, MSR are left out of uvm_reg_bit_bash_seq and of the reset compare of
// uvm_reg_hw_reset_seq (NO_REG_BIT_BASH_TEST, NO_REG_HW_RESET_TEST). Nothing else
// is excluded. Why: RBR pops the FIFO, IIR / LSR / MSR follow the FIFO and
// interrupt state, so a write-then-read-back or a fixed reset value does not
// exist for them.
// =============================================================================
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

    // =========================================================================
    // uart_env: UART agent, coverage, predictor, scoreboard and register model
    // =========================================================================
    class uart_env extends base_env #(uart_config, uart_agent, uart_scoreboard, uart_subscriber, uart_predictor);

        `uvm_component_utils(uart_env)

        function new (string name = "uart_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uart_reg_block                regmodel;
        apb_reg_adapter #(uart_item)  adapter;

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
            // THR, FCR are write-only: UVM refuses to read them (UVM/REG/WRTEONLY), so the
            // reset compare and the read-back access test cannot run on them. THR's byte
            // stream is checked by the scoreboard, FCR (8 bits wide: uvm_reg_bit_bash_seq bashes every bit of the byte, and only an all-WO field is skipped) by the IIR[7:6] compare of the predictor, no backdoor.
            foreach(wo_regs[i])
            begin
                uvm_resource_db #(bit)::set({"REG::", wo_regs[i].get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
                uvm_resource_db #(bit)::set({"REG::", wo_regs[i].get_full_name()}, "NO_REG_ACCESS_TEST", 1, this);
            end
        endfunction:build_phase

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

// Used by decode_test_pkg and risc_test_pkg.
package decode_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_agent_pkg::*;
    import decode_scoreboard_pkg::*;
    import decode_subscriber_pkg::*;
    import decode_predictor_pkg::*;
    import decode_config_pkg::*;
    import decode_reg_block_pkg::*;
    import decode_reg_checker_pkg::*;

    // Used by decode_test_pkg and risc_test_pkg.
    class decode_env extends base_env #(decode_config, decode_agent, decode_scoreboard, decode_subscriber, decode_predictor);

        `uvm_component_utils(decode_env)

        // Constructs the decode_env component with its name and parent.
        function new (string name = "decode_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        decode_reg_block   decode_regs;
        decode_reg_checker reg_checker;

        // Creates the register block and the register checker, and publishes the register block.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            decode_regs = decode_reg_block::type_id::create("decode_regs");
            decode_regs.build();
            decode_regs.lock_model();
            uvm_config_db #(decode_reg_block)::set(this,"predictor","REG_BLOCK",decode_regs);
            uvm_config_db #(decode_reg_block)::set(this,"reg_checker","REG_BLOCK",decode_regs);
            reg_checker = decode_reg_checker::type_id::create("reg_checker",this);
        endfunction:build_phase

    endclass:decode_env

endpackage:decode_env_pkg

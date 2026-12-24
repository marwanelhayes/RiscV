// Used by risc_test_pkg and fetch_test_pkg.
package fetch_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import fetch_agent_pkg::*;
    import fetch_scoreboard_pkg::*;
    import fetch_subscriber_pkg::*;
    import fetch_predictor_pkg::*;
    import fetch_config_pkg::*;
    import fetch_reg_block_pkg::*;
    import fetch_mem_checker_pkg::*;

    // Used by risc_test_pkg and fetch_test_pkg.
    class fetch_env extends base_env #(fetch_config, fetch_agent, fetch_scoreboard, fetch_subscriber, fetch_predictor);

        `uvm_component_utils(fetch_env)

        // Constructs the fetch_env component with its name and parent.
        function new (string name = "fetch_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        fetch_reg_block   fetch_regs;
        fetch_mem_checker mem_checker;

        // Builds and locks the register block, then creates the memory checker.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            fetch_regs = fetch_reg_block::type_id::create("fetch_regs");
            fetch_regs.build();
            fetch_regs.lock_model();
            uvm_config_db #(fetch_reg_block)::set(this, "mem_checker", "REG_BLOCK", fetch_regs);
            mem_checker = fetch_mem_checker::type_id::create("mem_checker",this);
        endfunction:build_phase

    endclass:fetch_env

endpackage:fetch_env_pkg

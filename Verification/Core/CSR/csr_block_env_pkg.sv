// Used by csr_test_pkg.
package csr_block_env_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import irq_agent_pkg::*;
    import csr_seq_pkg::*;
    import csr_env_pkg::*;

    // Used by csr_test: the CSR environment with the active interrupt agent and the virtual sequencer.
    class csr_block_env extends csr_env;

        `uvm_component_utils(csr_block_env)

        // Constructs the environment with the given name and parent.
        function new (string name = "csr_block_env", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        irq_config     irq_cfg;
        irq_agent      irq;
        csr_vsequencer csr_vsqr;

        // Builds the interrupt agent and the virtual sequencer.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            irq_cfg = irq_config::type_id::create("irq_cfg");
            irq_cfg.load(this, "IRQ_INTF", UVM_ACTIVE);
            uvm_config_db #(irq_config)::set(this, "irq", "CONFG", irq_cfg);
            irq = irq_agent::type_id::create("irq", this);
            csr_vsqr = csr_vsequencer::type_id::create("csr_vsqr", this);
        endfunction:build_phase

        // Connects the virtual sequencer to both agents.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            csr_vsqr.csr_sqr = agent.seq;
            csr_vsqr.irq_sqr = irq.seq;
            main_sqr = csr_vsqr;
        endfunction:connect_phase

    endclass:csr_block_env

endpackage:csr_block_env_pkg

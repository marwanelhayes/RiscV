// Used by ddr5_top.
package ddr5_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ddr5_env_pkg::*;
    import ddr5_agent_pkg::*;
    import ddr5_vseq_pkg::*;

    // Used by ddr5_top via run_test: starts the sequence that +DDR5_TEST names.
    class ddr5_test extends base_test;

        `uvm_component_utils(ddr5_test)

        // Constructs the test.
        function new (string name = "ddr5_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        ddr5_env    env;
        ddr5_config configuration;

        // Creates the port configuration and the environment.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            configuration = ddr5_config::type_id::create("configuration");
            configuration.load(this, "PHY_INTF", UVM_PASSIVE);
            uvm_config_db #(ddr5_config)::set(this, "env", "CONFG", configuration);
            env = ddr5_env::type_id::create("env", this);
        endfunction:build_phase

        // Runs the named sequence under an objection.
        virtual task run_phase (uvm_phase phase);
            uvm_sequence_base seq;
            string test;
            super.run_phase(phase);
            if (!$value$plusargs("DDR5_TEST=%s", test))
                `uvm_fatal(get_type_name(), "no +DDR5_TEST=<name>")
            // Selects the sequence class of the test name.
            case (test)
                "axi_basic_rw_vseq":            seq = axi_basic_rw_vseq::type_id::create("seq");
                "axi_reset_each_state_vseq":    seq = axi_reset_each_state_vseq::type_id::create("seq");
                "axi_handshake_hold_vseq":      seq = axi_handshake_hold_vseq::type_id::create("seq");
                "axi_ready_levels_vseq":        seq = axi_ready_levels_vseq::type_id::create("seq");
                "axi_write_order_vseq":         seq = axi_write_order_vseq::type_id::create("seq");
                "axi_incr_lengths_vseq":        seq = axi_incr_lengths_vseq::type_id::create("seq");
                "axi_fixed_lanes_vseq":         seq = axi_fixed_lanes_vseq::type_id::create("seq");
                "axi_wrap_offsets_vseq":        seq = axi_wrap_offsets_vseq::type_id::create("seq");
                "axi_boundary_4k_vseq":         seq = axi_boundary_4k_vseq::type_id::create("seq");
                "axi_strobe_patterns_vseq":     seq = axi_strobe_patterns_vseq::type_id::create("seq");
                "axi_narrow_unaligned_vseq":    seq = axi_narrow_unaligned_vseq::type_id::create("seq");
                "axi_legal_combo_sweep_vseq":   seq = axi_legal_combo_sweep_vseq::type_id::create("seq");
                "axi_id_return_vseq":           seq = axi_id_return_vseq::type_id::create("seq");
                "axi_refused_vseq":             seq = axi_refused_vseq::type_id::create("seq");
                "axi_same_address_order_vseq":  seq = axi_same_address_order_vseq::type_id::create("seq");
                "axi_long_stall_vseq":          seq = axi_long_stall_vseq::type_id::create("seq");
                "apb_timing_vseq":              seq = apb_timing_vseq::type_id::create("seq");
                "apb_reset_vseq":               seq = apb_reset_vseq::type_id::create("seq");
                "apb_register_map_vseq":        seq = apb_register_map_vseq::type_id::create("seq");
                "apb_strobes_vseq":             seq = apb_strobes_vseq::type_id::create("seq");
                "apb_errors_vseq":              seq = apb_errors_vseq::type_id::create("seq");
                "apb_lock_vseq":                seq = apb_lock_vseq::type_id::create("seq");
                "ddr_init_real_times_vseq":     seq = ddr_init_real_times_vseq::type_id::create("seq");
                "ddr_init_sequence_vseq":       seq = ddr_init_sequence_vseq::type_id::create("seq");
                "ddr_training_handshake_vseq":  seq = ddr_training_handshake_vseq::type_id::create("seq");
                "ddr_training_no_end_vseq":     seq = ddr_training_no_end_vseq::type_id::create("seq");
                "ddr_cmd_encoding_walk_vseq":   seq = ddr_cmd_encoding_walk_vseq::type_id::create("seq");
                "ddr_address_walk_vseq":        seq = ddr_address_walk_vseq::type_id::create("seq");
                "ddr_same_bank_min_vseq":       seq = ddr_same_bank_min_vseq::type_id::create("seq");
                "ddr_turnaround_pairs_vseq":    seq = ddr_turnaround_pairs_vseq::type_id::create("seq");
                "ddr_register_times_vseq":      seq = ddr_register_times_vseq::type_id::create("seq");
                "ddr_long_times_vseq":         seq = ddr_long_times_vseq::type_id::create("seq");
                "ddr_dll_wait_vseq":           seq = ddr_dll_wait_vseq::type_id::create("seq");
                "ddr_init_time_bits_vseq":     seq = ddr_init_time_bits_vseq::type_id::create("seq");
                "axi_ready_edge_vseq":         seq = axi_ready_edge_vseq::type_id::create("seq");
                "ddr_burst_data_order_vseq":    seq = ddr_burst_data_order_vseq::type_id::create("seq");
                "ddr_mask_walk_vseq":           seq = ddr_mask_walk_vseq::type_id::create("seq");
                "ddr_write_blocks_vseq":        seq = ddr_write_blocks_vseq::type_id::create("seq");
                "ddr_queue_order_vseq":         seq = ddr_queue_order_vseq::type_id::create("seq");
                "ddr_credit_limit_vseq":        seq = ddr_credit_limit_vseq::type_id::create("seq");
                "ddr_stalled_read_vseq":        seq = ddr_stalled_read_vseq::type_id::create("seq");
                "ddr_read_delay_vseq":          seq = ddr_read_delay_vseq::type_id::create("seq");
                "ddr_refresh_interval_vseq":    seq = ddr_refresh_interval_vseq::type_id::create("seq");
                "ddr_refresh_rate_change_vseq": seq = ddr_refresh_rate_change_vseq::type_id::create("seq");
                "ddr_refresh_under_load_vseq":  seq = ddr_refresh_under_load_vseq::type_id::create("seq");
                "ddr_reset_each_state_vseq":    seq = ddr_reset_each_state_vseq::type_id::create("seq");
                "ddr_reset_stale_read_vseq":    seq = ddr_reset_stale_read_vseq::type_id::create("seq");
                "ddr_ready_order_vseq":         seq = ddr_ready_order_vseq::type_id::create("seq");
                "ddr_clock_ratios_vseq":        seq = ddr_clock_ratios_vseq::type_id::create("seq");
                "axi_rand_vseq":                seq = axi_rand_vseq::type_id::create("seq");
                "axi_stall_rand_vseq":          seq = axi_stall_rand_vseq::type_id::create("seq");
                "hazard_rand_vseq":             seq = hazard_rand_vseq::type_id::create("seq");
                "apb_rand_vseq":                seq = apb_rand_vseq::type_id::create("seq");
                "init_rand_vseq":               seq = init_rand_vseq::type_id::create("seq");
                "timing_rand_vseq":             seq = timing_rand_vseq::type_id::create("seq");
                "refresh_rand_vseq":            seq = refresh_rand_vseq::type_id::create("seq");
                "reset_rand_vseq":              seq = reset_rand_vseq::type_id::create("seq");
                default:                        `uvm_fatal(get_type_name(), {"unknown test ", test})
            endcase
            phase.raise_objection(this);
            seq.start(env.vsqr);
            phase.drop_objection(this);
        endtask:run_phase

    endclass:ddr5_test

endpackage:ddr5_test_pkg

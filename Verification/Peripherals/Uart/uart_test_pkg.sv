// =============================================================================
// uart_test_pkg.sv
// -----------------------------------------------------------------------------
// UART test: active uart_env driven by uart_seq.
//
// Before the random traffic the three built-in RAL sequences run through the
// frontdoor (reset values first, while the DUT is still at reset, then
// access and bit-bash); after it uart_drain_seq empties the RX FIFO so the
// scoreboard byte-stream check can demand that no byte is left.
// Configuration, environment, main sequence and objection handling come from
// tb_base_pkg::block_test.
// =============================================================================
package uart_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_env_pkg::*;
    import uart_seq_pkg::*;
    import uart_config_pkg::*;

    // =========================================================================
    // uart_test: stand-alone UART test
    // =========================================================================
    class uart_test extends block_test #(uart_config, uart_env, uart_seq, virtual uart_interface);

        `uvm_component_utils(uart_test)

        function new (string name = "uart_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        virtual task pre_main ();
            uvm_reg_hw_reset_seq reset_seq;
            uvm_reg_access_seq   access_seq;
            uvm_reg_bit_bash_seq bash_seq;
            reset_seq = uvm_reg_hw_reset_seq::type_id::create("reset_seq");
            reset_seq.model = env.regmodel;
            reset_seq.start(null);
            access_seq = uvm_reg_access_seq::type_id::create("access_seq");
            access_seq.model = env.regmodel;
            access_seq.start(null);
            bash_seq = uvm_reg_bit_bash_seq::type_id::create("bash_seq");
            bash_seq.model = env.regmodel;
            bash_seq.start(null);
        endtask:pre_main

        virtual task post_main ();
            uart_drain_seq drain_seq;
            drain_seq = uart_drain_seq::type_id::create("drain_seq");
            drain_seq.start(env.agent.seq);
        endtask:post_main

    endclass:uart_test

endpackage:uart_test_pkg

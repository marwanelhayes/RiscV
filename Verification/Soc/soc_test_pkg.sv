// Used by soc_top via import.
package soc_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import soc_config_pkg::*;
    import soc_env_pkg::*;
    import soc_seq_pkg::*;
    import soc_console_pkg::*;
    import axi_slave_item_pkg::*;

    localparam int SOC_TIMEOUT_CYCLES = 500000;
    localparam int SOC_DRAIN_CYCLES   = 64;

    // Used by the SoC tests as the base class: runs a program beside the main sequence and reports how it ended.
    virtual class soc_base_test #(type SEQ = soc_vseq) extends block_test #(soc_config, soc_env, SEQ, virtual soc_interface);

        longint unsigned max_cycles = SOC_TIMEOUT_CYCLES;
        longint unsigned cycle;
        bit              timed_out;
        string           reason = "max_cycles";

        localparam int HEARTBEAT_LOG2 = 24;

        // Constructs the SoC test under the given name and parent.
        function new (string name = "soc_base_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        // Reads the cycle budget of the run and the clock divider of the top.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(int)::get(this, "", "PCLK_DIV", configuration.pclk_div))
                `uvm_fatal(get_type_name(), "Couldn't receive the clock divider")
            void'($value$plusargs("SOC_TIMEOUT=%d", max_cycles));
            void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
            run_limit = 2 * (max_cycles + SOC_DRAIN_CYCLES) * CLK_PERIOD * 1ns;
        endfunction:build_phase

        // Counts the clock cycles after reset, prints a heartbeat, and sets timed_out at the cycle budget.
        task count_cycles ();
            forever
            begin
                @(configuration.vif.pck);
                cycle++;
                if(cycle[HEARTBEAT_LOG2-1:0] == 0)
                    `uvm_info(get_type_name(), $sformatf("[hb] cycle %0d minstret %0d pc %h priv %0d", cycle, configuration.vif.pck.Minstret,
                                                         configuration.vif.pck.PcM, configuration.vif.pck.Priv), UVM_LOW)
                if(cycle == max_cycles)
                    timed_out = 1;
            end
        endtask:count_cycles

        // Returns 1 when the program ended with the finisher result that this test wants.
        virtual function bit good_finish ();
            return configuration.vif.pck.SimPass && (configuration.vif.pck.SimCode == 0);
        endfunction:good_finish

        // Compares the UART output with the expected file of the program, when there is one.
        function void check_output ();
            string path = program_file("uart.expect");
            string expected;
            int    c;
            int    fd = $fopen(path, "r");
            if(fd == 0)
                return;
            c = $fgetc(fd);
            while(c != -1)
            begin
                expected = {expected, $sformatf("%c", c)};
                c = $fgetc(fd);
            end
            $fclose(fd);
            if(env.console.text != expected)
                `uvm_error(get_type_name(), $sformatf("UART output differs from %s\n  got     : \"%s\"\n  expected: \"%s\"", path, env.console.text, expected))
            else
                `uvm_info(get_type_name(), $sformatf("UART output matches %s (%0d bytes)", path, expected.len()), UVM_LOW)
        endfunction:check_output

        // Waits for the finisher, the done string or the cycle budget, and then tells the main sequence to end.
        task watch_program ();
            fork
                begin
                    @(configuration.vif.pck iff configuration.vif.pck.SimFinish === 1'b1);
                    reason = "finisher";
                end
                wait (timed_out);
                begin
                    wait (env.console.done);
                    reason = "uart_done";
                end
            join_any
            main_sequence.ended = 1;
        endtask:watch_program

        // Waits for the end of reset and starts to watch the program.
        virtual task pre_main ();
            @(configuration.vif.pck iff configuration.vif.pck.rst === 1'b1);
            `uvm_info(get_type_name(), $sformatf("Starting the SoC program, budget %0d cycles", max_cycles), UVM_LOW)
            fork
                count_cycles();
                watch_program();
            join_none
        endtask:pre_main

        // Waits for the end of the program, lets the chip settle, checks the UART output and reports the result.
        virtual task post_main ();
            uvm_event         final_ev = uvm_event_pool::get_global("ISS_FINAL");
            uvm_report_server rs = uvm_report_server::get_server();
            bit               ok;
            string            directed;
            wait (main_sequence.ended);
            ok = (reason == "uart_done") || (reason == "finisher" && good_finish());
            if(!ok)
                `uvm_error(get_type_name(), $sformatf("wrong end of the program: %s after %0d cycles, pass=%0d code=%0d", reason, cycle,
                                                      configuration.vif.pck.SimPass, configuration.vif.pck.SimCode))
            repeat(SOC_DRAIN_CYCLES) @(configuration.vif.pck);
            final_ev.trigger();
            @(configuration.vif.pck);
            check_output();
            ok &= (rs.get_severity_count(UVM_ERROR) == 0) && (rs.get_severity_count(UVM_FATAL) == 0);
            `uvm_info(get_type_name(), $sformatf("SOC RESULT %s reason=%s cycles=%0d minstret=%0d", ok ? "PASS" : "FAIL", reason, cycle, configuration.vif.pck.Minstret), UVM_LOW)
            if(ok && $value$plusargs("DIRECTED=%s", directed))
                `uvm_info("DIRECTED", {"DIRECTED ", directed}, UVM_LOW)
        endtask:post_main

    endclass:soc_base_test

    // Used by soc_top via run_test("soc_test"): one program with the receive file of the command line.
    class soc_test extends soc_base_test #(soc_vseq);

        `uvm_component_utils(soc_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_test

    // Used by regress.sh: the traffic program under random received bytes.
    class soc_irq_test extends soc_base_test #(soc_irq_vseq);

        `uvm_component_utils(soc_irq_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_irq_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_irq_test

    // Used by regress.sh: the traffic program under bursts that overflow the receive FIFO.
    class soc_overflow_test extends soc_base_test #(soc_overflow_vseq);

        `uvm_component_utils(soc_overflow_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_overflow_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_overflow_test

    // Used by regress.sh: the traffic program with resets in the middle.
    class soc_reset_test extends soc_base_test #(soc_reset_vseq);

        `uvm_component_utils(soc_reset_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_reset_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_reset_test

    // Used by regress.sh: the traffic program with random memory stalls.
    class soc_stall_test extends soc_base_test #(soc_stall_vseq);

        `uvm_component_utils(soc_stall_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_stall_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_stall_test

    // Used by regress.sh: the traffic program with bursts, stalls and resets.
    class soc_mix_test extends soc_base_test #(soc_mix_vseq);

        `uvm_component_utils(soc_mix_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_mix_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_mix_test

    // Used by soc_error_test: the alternating error window up to the first mark, then one window change per program mark.
    class soc_wberr_vseq extends soc_vseq;

        `uvm_object_utils(soc_wberr_vseq)

        // Constructs the virtual sequence.
        function new (string name = "soc_wberr_vseq");
            super.new(name);
        endfunction:new

        localparam logic [7:0] GO_BYTE = 8'h67;

        // Holds the error window of the error page on or off.
        task window (bit on, axi_resp_t resp);
            axi_slave_item it = axi_slave_item::type_id::create("it");
            it.NoError.constraint_mode(0);
            if(!it.randomize() with {ErrOn == on; ErrBase == ERROR_PAGE; ErrLast == ERROR_PAGE + 32'hFFF; StallPct == 0;
                                     Cycles <= 400; ErrResp == resp;})
                `uvm_error(get_type_name(), "Error window randomization failed")
            send_on(p_sequencer.mem_sqr, it);
        endtask:window

        // Sets the window, lets the program go on and holds the window until its next mark.
        task answer (bit on, axi_resp_t resp, string mark);
            window(on, resp);
            send_byte(1, GO_BYTE);
            while(!ended && !p_sequencer.console.ends_with(mark))
                window(on, resp);
        endtask:answer

        // Runs the plain error sequence up to the first mark and then follows the marks of the program.
        virtual task body ();
            soc_error_vseq first = soc_error_vseq::type_id::create("first");
            fork
                first.start(p_sequencer);
                begin
                    while(!ended && !p_sequencer.console.ends_with("A"))
                        idle(100);
                    first.ended = 1;
                end
            join
            answer(1'b0, AXI_SLVERR, "B");
            answer(1'b1, AXI_SLVERR, "C");
            answer(1'b0, AXI_SLVERR, "D");
            answer(1'b1, AXI_DECERR, "E");
            window(1'b0, AXI_SLVERR);
            send_byte(1, GO_BYTE);
            `uvm_info("DIRECTED", "DIRECTED soc_writeback_error", UVM_LOW)
        endtask:body

    endclass:soc_wberr_vseq

    // Used by regress.sh: a program that accesses a memory page with error responses.
    class soc_error_test extends soc_base_test #(soc_wberr_vseq);

        `uvm_component_utils(soc_error_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_error_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_error_test

    // Used by regress.sh: the program must end with the fail code of the finisher.
    class soc_fail_test extends soc_test;

        `uvm_component_utils(soc_fail_test)

        // Constructs the test under the given name and parent.
        function new (string name = "soc_fail_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        localparam logic [15:0] FAIL_CODE = 16'h002A;

        // Returns 1 when the finisher reported a fail with the expected code.
        virtual function bit good_finish ();
            return !configuration.vif.pck.SimPass && (configuration.vif.pck.SimCode == FAIL_CODE);
        endfunction:good_finish

    endclass:soc_fail_test

endpackage:soc_test_pkg

// =============================================================================
// soc_test_pkg.sv
// -----------------------------------------------------------------------------
// soc_test: one directed program on riscv_soc (card B7 W6, contract in
// Verification/Soc/README.md). A system test like risc_compliance_test: the
// checkers are commit_checker (ISS + Spike lock-step at VIRT_MAP) and the bound
// SVA; this class only runs the program and judges its end:
//   - reset, then the UART TX writer (uart.log in the sim directory) and, with
//     +UART_RX=<file>, the RX injection (lines "<delay> <hex byte>")
//   - the run ends on SimFinish (finisher write) or after +SOC_TIMEOUT clocks
//     (default SOC_TIMEOUT_CYCLES): no finish is an error, a fail code is an error
//   - drain, then "ISS_FINAL" (the checker's end-of-program checks), then the
//     UART stream must equal <program>/uart.expect byte for byte when it exists
// =============================================================================
package soc_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;

    localparam int SOC_TIMEOUT_CYCLES = 500000;
    localparam int SOC_DRAIN_CYCLES   = 64;     // the finisher store commits, any TX byte lands

    // === soc_test: run one SoC program to its finisher write ===
    class soc_test extends uvm_test;

        `uvm_component_utils(soc_test)

        virtual soc_interface intf;
        int    timeout = SOC_TIMEOUT_CYCLES;
        string uart_text;                       // every TX byte, in order
        int    log_fd;

        function new (string name = "soc_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(virtual soc_interface)::get(this, "", "INTF", intf))
                `uvm_fatal(get_type_name(), "Couldn't receive soc interface")
            void'($value$plusargs("SOC_TIMEOUT=%d", timeout));
        endfunction:build_phase

        // TX bytes into uart.log and uart_text
        task uart_tx ();
            forever
            begin
                @(intf.pck);
                if(intf.pck.UartTxValid)
                begin
                    uart_text = {uart_text, $sformatf("%c", intf.pck.UartTxByte)};
                    $fwrite(log_fd, "%c", intf.pck.UartTxByte);
                    $fflush(log_fd);
                end
            end
        endtask:uart_tx

        // RX injection: "<delay> <hex byte>" per line; other lines (blank, #) are skipped
        task uart_rx (string path);
            int    fd;
            int    delay;
            int    value;
            string line;
            fd = $fopen(path, "r");
            if(fd == 0)
                `uvm_fatal(get_type_name(), $sformatf("cannot open the UART RX file %s", path))
            while($fgets(line, fd))
            begin
                if($sscanf(line, "%d %h", delay, value) == 2)
                    intf.rx_byte(delay, 8'(value));
            end
            $fclose(fd);
        endtask:uart_rx

        function string read_file (string path);
            int fd;
            int c;
            string s = "";
            fd = $fopen(path, "r");
            c = $fgetc(fd);
            while(c != -1)
            begin
                s = {s, $sformatf("%c", c)};
                c = $fgetc(fd);
            end
            $fclose(fd);
            return s;
        endfunction:read_file

        virtual task run_phase (uvm_phase phase);
            uvm_event final_ev = uvm_event_pool::get_global("ISS_FINAL");
            string    rx_file;
            string    expect_file;
            string    expected;
            bit       finished;
            int       fd;

            phase.raise_objection(this);
            log_fd = $fopen("uart.log", "w");
            intf.initialize();
            `uvm_info(get_type_name(), $sformatf("Starting the SoC program, budget %0d cycles", timeout), UVM_LOW)
            fork
                uart_tx();
            join_none
            if($value$plusargs("UART_RX=%s", rx_file))
            fork
                uart_rx(rx_file);
            join_none

            fork
                begin
                    fork
                        begin
                            @(intf.pck iff intf.pck.SimFinish);
                            finished = 1;
                        end
                        repeat(timeout) @(intf.pck);
                    join_any
                    disable fork;
                end
            join

            if(!finished)
                `uvm_error(get_type_name(), $sformatf("no finisher write within %0d cycles", timeout))
            else if(!intf.pck.SimPass)
                `uvm_error(get_type_name(), $sformatf("FAIL: the program wrote the finisher fail code %0d", intf.pck.SimCode))
            else
                `uvm_info(get_type_name(), "PASS: the program wrote the finisher pass code", UVM_LOW)

            repeat(SOC_DRAIN_CYCLES) @(intf.pck);
            final_ev.trigger();
            @(intf.pck);

            expect_file = program_file("uart.expect");
            fd = $fopen(expect_file, "r");
            if(fd != 0)
            begin
                $fclose(fd);
                expected = read_file(expect_file);
                if(uart_text != expected)
                    `uvm_error(get_type_name(), $sformatf("UART output differs from %s\n  got     : \"%s\"\n  expected: \"%s\"",
                                                          expect_file, uart_text, expected))
                else
                    `uvm_info(get_type_name(), $sformatf("UART output matches %s (%0d bytes)", expect_file, expected.len()), UVM_LOW)
            end
            $fclose(log_fd);
            phase.drop_objection(this);
        endtask:run_phase

    endclass:soc_test

endpackage:soc_test_pkg

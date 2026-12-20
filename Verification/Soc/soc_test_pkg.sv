// Used by soc_top via import.
package soc_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;

    localparam int SOC_TIMEOUT_CYCLES = 500000;
    localparam int SOC_DRAIN_CYCLES   = 64;

    // Used by soc_top via run_test("soc_test").
    class soc_test extends uvm_test;

        `uvm_component_utils(soc_test)

        virtual soc_interface intf;
        longint unsigned max_cycles = SOC_TIMEOUT_CYCLES;
        string uart_text;
        string tail;
        string done_str;
        string rx_after = "# ";
        int    rx_gap = 20000;
        bit    system;
        bit    rx_go;
        bit    uart_done;
        bit    timed_out;
        longint unsigned cycle;
        int    log_fd;

        localparam int TAIL_MAX = 256;
        localparam int HEARTBEAT_LOG2 = 24;

        // Constructs the SoC test under the given name and parent.
        function new (string name = "soc_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        // Reads the interface and the plusargs that set the cycle budget and UART options.
        virtual function void build_phase (uvm_phase phase);
            int unsigned soc_timeout;
            super.build_phase(phase);
            if(!uvm_config_db #(virtual soc_interface)::get(this, "", "INTF", intf))
                `uvm_fatal(get_type_name(), "Couldn't receive soc interface")
            if($value$plusargs("SOC_TIMEOUT=%d", soc_timeout))
                max_cycles = soc_timeout;
            void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
            void'($value$plusargs("UART_DONE=%s", done_str));
            void'($value$plusargs("UART_RX_AFTER=%s", rx_after));
            void'($value$plusargs("UART_RX_GAP=%d", rx_gap));
            system = $test$plusargs("IMAGE");
        endfunction:build_phase

        // Returns 1 when the UART tail ends with s.
        function automatic bit tx_ends_with (string s);
            int n = s.len();
            return (n != 0) && (tail.len() >= n) && (tail.substr(tail.len() - n, tail.len() - 1) == s);
        endfunction:tx_ends_with

        // Appends each transmitted UART byte to the log file, uart_text and tail.
        task uart_tx ();
            forever
            begin
                @(intf.pck);
                if(intf.pck.UartTxValid)
                begin
                    string c = $sformatf("%c", intf.pck.UartTxByte);
                    if(!system)
                        uart_text = {uart_text, c};
                    tail = {tail, c};
                    if(tail.len() > TAIL_MAX)
                        tail = tail.substr(tail.len() - TAIL_MAX, tail.len() - 1);
                    $fwrite(log_fd, "%c", intf.pck.UartTxByte);
                    if(intf.pck.UartTxByte == 8'h0A)
                        $fflush(log_fd);
                    if(tx_ends_with(rx_after))
                        rx_go = 1;
                    if(tx_ends_with(done_str))
                        uart_done = 1;
                end
            end
        endtask:uart_tx

        // Counts clock cycles, prints a heartbeat, and sets timed_out at the cycle budget.
        task count_cycles ();
            forever
            begin
                @(intf.pck);
                cycle++;
                if(cycle[HEARTBEAT_LOG2-1:0] == 0)
                    $display("[hb] cycle %0d minstret %0d pc %h priv %0d", cycle, intf.pck.Minstret, intf.pck.PcM, intf.pck.Priv);
                if(cycle == max_cycles)
                    timed_out = 1;
            end
        endtask:count_cycles

        // Injects every byte of the file as raw UART RX, rx_gap clocks apart, once rx_go is set.
        task uart_rx_raw (string path);
            int fd;
            int c;
            wait(rx_go);
            fd = $fopen(path, "r");
            if(fd == 0)
                `uvm_fatal(get_type_name(), $sformatf("cannot open the UART RX file %s", path))
            c = $fgetc(fd);
            while(c != -1)
            begin
                intf.rx_byte(rx_gap, 8'(c));
                c = $fgetc(fd);
            end
            $fclose(fd);
        endtask:uart_rx_raw

        // Injects the RX bytes listed as "<delay> <hex byte>" per line, skipping other lines.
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

        // Returns the contents of a file as a string.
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

        // Runs the program to its finisher or budget, checks the UART output and reports the result.
        virtual task run_phase (uvm_phase phase);
            uvm_event final_ev = uvm_event_pool::get_global("ISS_FINAL");
            string    rx_file;
            string    log_path;
            string    reason;
            string    expect_file;
            string    expected;
            bit       finished;
            int       fd;

            phase.raise_objection(this);
            if(!$value$plusargs("UART_LOG=%s", log_path))
                log_path = "uart.log";
            log_fd = $fopen(log_path, "w");
            intf.initialize();
            `uvm_info(get_type_name(), $sformatf("Starting the SoC program, budget %0d cycles", max_cycles), UVM_LOW)
            fork
                uart_tx();
                count_cycles();
            join_none
            if($value$plusargs("UART_RX=%s", rx_file))
            fork
                if(system)
                    uart_rx_raw(rx_file);
                else
                    uart_rx(rx_file);
            join_none

            fork
                begin
                    fork
                        begin
                            @(intf.pck iff intf.pck.SimFinish);
                            finished = 1;
                        end
                        wait(timed_out);
                        wait(uart_done);
                    join_any
                    disable fork;
                end
            join

            if(finished)
                reason = "finisher";
            else if(uart_done)
                reason = "uart_done";
            else
                reason = "max_cycles";

            if(uart_done && !finished)
                `uvm_info(get_type_name(), $sformatf("PASS candidate: the UART output ended with \"%s\"", done_str), UVM_LOW)
            else if(!finished)
                `uvm_error(get_type_name(), $sformatf("no finisher write within %0d cycles", max_cycles))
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

            begin
                uvm_report_server rs = uvm_report_server::get_server();
                bit ok = (finished ? intf.pck.SimPass : uart_done) &&
                         (rs.get_severity_count(UVM_ERROR) == 0) && (rs.get_severity_count(UVM_FATAL) == 0);
                $display("SOC RESULT %s reason=%s cycles=%0d minstret=%0d", ok ? "PASS" : "FAIL", reason, cycle, intf.pck.Minstret);
            end
            phase.drop_objection(this);
        endtask:run_phase

    endclass:soc_test

endpackage:soc_test_pkg

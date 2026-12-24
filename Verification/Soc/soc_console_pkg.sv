// Used by soc_seq_pkg, soc_env_pkg and soc_test_pkg.
package soc_console_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uart_line_item_pkg::*;

    // Used by soc_env as the terminal on the UART transmit line: it writes the log file and watches for its trigger strings.
    class soc_console extends uvm_subscriber #(uart_line_item);

        `uvm_component_utils(soc_console)

        // Constructs the console component.
        function new (string name = "soc_console", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        localparam int TAIL_MAX = 256;

        string text;
        string tail;
        string done_str;
        string rx_after = "# ";
        bit    system;
        bit    rx_go;
        bit    done;
        int    log_fd;

        // Opens the log file and reads the trigger strings from the command line.
        virtual function void build_phase (uvm_phase phase);
            string log_path = "uart.log";
            super.build_phase(phase);
            void'($value$plusargs("UART_LOG=%s", log_path));
            void'($value$plusargs("UART_DONE=%s", done_str));
            void'($value$plusargs("UART_RX_AFTER=%s", rx_after));
            log_fd = $fopen(log_path, "w");
        endfunction:build_phase

        // Returns 1 when the output ends with s.
        function bit ends_with (string s);
            int n = s.len();
            return (n != 0) && (tail.len() >= n) && (tail.substr(tail.len() - n, tail.len() - 1) == s);
        endfunction:ends_with

        // Appends one transmitted byte to the log file and the output, and checks the trigger strings.
        virtual function void write (uart_line_item t);
            string c = $sformatf("%c", t.TxByte);
            if(t.TxValid !== 1'b1)
                return;
            if(!system)
                text = {text, c};
            tail = {tail, c};
            if(tail.len() > TAIL_MAX)
                tail = tail.substr(tail.len() - TAIL_MAX, tail.len() - 1);
            $fwrite(log_fd, "%c", t.TxByte);
            if(t.TxByte == 8'h0A)
                $fflush(log_fd);
            rx_go |= ends_with(rx_after);
            done |= ends_with(done_str);
        endfunction:write

        // Closes the log file.
        virtual function void final_phase (uvm_phase phase);
            super.final_phase(phase);
            $fclose(log_fd);
        endfunction:final_phase

    endclass:soc_console

endpackage:soc_console_pkg

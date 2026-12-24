// Used by soc_env_pkg and soc_test_pkg.
package soc_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import uart_line_item_pkg::*;
    import axi_slave_item_pkg::*;
    import soc_console_pkg::*;

    localparam logic [7:0] END_BYTE = 8'h04;
    localparam logic [SOC_ADDR_WIDTH-1:0] ERROR_PAGE = 32'h8380_0000;

    // Used by soc_env and soc_vseq: one handle per active agent, and the console.
    class soc_vsequencer extends base_vsequencer;

        `uvm_component_utils(soc_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "soc_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(uart_line_item) line_sqr;
        uvm_sequencer #(axi_slave_item) mem_sqr;
        soc_console                     console;

    endclass:soc_vsequencer

    // Used by soc_test and soc_fail_test as the main sequence: plays the receive file of the command line, if there is one.
    class soc_vseq extends base_vseq #(soc_vsequencer);

        `uvm_object_utils(soc_vseq)

        // Constructs the virtual sequence.
        function new (string name = "soc_vseq");
            super.new(name);
        endfunction:new

        int rx_gap = 20000;
        bit ended;

        // Receives one byte after a number of clock cycles.
        task send_byte (int unsigned gap, logic [7:0] value);
            uart_line_item it = uart_line_item::type_id::create("it");
            it.Delay = gap;
            it.RxByte = value;
            send_on(p_sequencer.line_sqr, it);
        endtask:send_byte

        // Receives every byte of an open file, one per gap, once the console has seen its trigger.
        task play_raw (int fd);
            int c;
            void'($value$plusargs("UART_RX_GAP=%d", rx_gap));
            wait (p_sequencer.console.rx_go || ended);
            c = $fgetc(fd);
            while(c != -1 && !ended)
            begin
                send_byte(rx_gap, 8'(c));
                c = $fgetc(fd);
            end
        endtask:play_raw

        // Receives the bytes listed as "<delay> <hex byte>" per line and skips the other lines.
        task play_list (int fd);
            int    delay;
            int    value;
            string line;
            while(!ended && $fgets(line, fd))
                if($sscanf(line, "%d %h", delay, value) == 2)
                    send_byte(delay, 8'(value));
        endtask:play_list

        // Waits for the end of the first reset, sets the rtc_i period when one is given, and plays the receive file.
        virtual task body ();
            string path;
            int    fd;
            int    rtc_ratio = 0;
            void'($value$plusargs("RTC_RATIO=%d", rtc_ratio));
            idle(1, rtc_ratio);
            if(!$value$plusargs("UART_RX=%s", path))
                return;
            fd = $fopen(path, "r");
            if(fd == 0)
                `uvm_fatal(get_type_name(), $sformatf("cannot open the UART RX file %s", path))
            if(p_sequencer.console.system)
                play_raw(fd);
            else
                play_list(fd);
            $fclose(fd);
        endtask:body

    endclass:soc_vseq

    // Used by soc_irq_test as the main sequence: random received bytes, with optional bursts, memory stalls and resets.
    class soc_irq_vseq extends soc_vseq;

        `uvm_object_utils(soc_irq_vseq)

        // Constructs the virtual sequence.
        function new (string name = "soc_irq_vseq");
            super.new(name);
        endfunction:new

        bit          bursts;
        bit          stalls;
        int unsigned resets;
        bit          stop;

        // Receives random bytes at random gaps, and bursts longer than the receive FIFO when they are on.
        task traffic ();
            uart_line_item it;
            while(!stop && !ended)
            begin
                repeat(bursts ? $urandom_range(1, 3 * UART_RX_DEPTH) : 1)
                begin
                    it = uart_line_item::type_id::create("it");
                    if(!it.randomize() with {RxByte != END_BYTE; Delay <= 1;})
                        `uvm_error(get_type_name(), "Byte randomization failed")
                    send_on(p_sequencer.line_sqr, it);
                end
                send_byte($urandom_range(200, 1500), 8'h55);
            end
        endtask:traffic

        // Changes the stall rate of the memory again and again, and ends without stalls so that the program can finish.
        task stall ();
            axi_slave_item it;
            while(stalls && !stop && !ended)
            begin
                it = axi_slave_item::type_id::create("it");
                if(!it.randomize())
                    `uvm_error(get_type_name(), "Memory behaviour randomization failed")
                send_on(p_sequencer.mem_sqr, it);
            end
            if(stalls && !ended)
            begin
                it = axi_slave_item::type_id::create("it");
                if(!it.randomize() with {StallPct == 0;})
                    `uvm_error(get_type_name(), "Memory behaviour randomization failed")
                send_on(p_sequencer.mem_sqr, it);
            end
        endtask:stall

        // Lets the program run, and resets the chip at random times, on a clock edge or between two edges.
        task run_time ();
            repeat(resets)
            begin
                idle($urandom_range(3000, 12000));
                reset($urandom_range(1, 20), 1'b1, $urandom_range(0, CLK_PERIOD - 1));
            end
            idle($urandom_range(15000, 25000));
            stop = 1;
        endtask:run_time

        // Runs the traffic for the run time and then sends the end byte until the program sees it.
        virtual task body ();
            idle();
            fork
                traffic();
                stall();
                run_time();
            join
            while(!ended)
                send_byte(2000, END_BYTE);
        endtask:body

    endclass:soc_irq_vseq

    // Used by soc_overflow_test as the main sequence: bursts that overflow the receive FIFO.
    class soc_overflow_vseq extends soc_irq_vseq;

        `uvm_object_utils(soc_overflow_vseq)

        // Constructs the virtual sequence with bursts on.
        function new (string name = "soc_overflow_vseq");
            super.new(name);
            bursts = 1;
        endfunction:new

    endclass:soc_overflow_vseq

    // Used by soc_reset_test as the main sequence: resets in the middle of the traffic.
    class soc_reset_vseq extends soc_irq_vseq;

        `uvm_object_utils(soc_reset_vseq)

        // Constructs the virtual sequence with resets on.
        function new (string name = "soc_reset_vseq");
            super.new(name);
            resets = $urandom_range(3, 6);
        endfunction:new

    endclass:soc_reset_vseq

    // Used by soc_stall_test as the main sequence: random memory stalls below the traffic.
    class soc_stall_vseq extends soc_irq_vseq;

        `uvm_object_utils(soc_stall_vseq)

        // Constructs the virtual sequence with stalls on.
        function new (string name = "soc_stall_vseq");
            super.new(name);
            stalls = 1;
        endfunction:new

    endclass:soc_stall_vseq

    // Used by soc_mix_test as the main sequence: bursts, stalls and resets together.
    class soc_mix_vseq extends soc_irq_vseq;

        `uvm_object_utils(soc_mix_vseq)

        // Constructs the virtual sequence with every disturbance on.
        function new (string name = "soc_mix_vseq");
            super.new(name);
            bursts = 1;
            stalls = 1;
            resets = $urandom_range(2, 4);
        endfunction:new

    endclass:soc_mix_vseq

    // Used by soc_wberr_vseq as its first part: one page of the memory answers every access with an error.
    class soc_error_vseq extends soc_vseq;

        `uvm_object_utils(soc_error_vseq)

        // Constructs the virtual sequence.
        function new (string name = "soc_error_vseq");
            super.new(name);
        endfunction:new

        // Keeps the error window open for the whole program and changes between the two error responses.
        virtual task body ();
            axi_slave_item it;
            axi_resp_t resp = AXI_SLVERR;
            idle();
            while(!ended)
            begin
                it = axi_slave_item::type_id::create("it");
                it.NoError.constraint_mode(0);
                if(!it.randomize() with {ErrOn == 1'b1; ErrBase == ERROR_PAGE; ErrLast == ERROR_PAGE + 32'hFFF; StallPct == 0;
                                         Cycles <= 400; ErrResp == resp;})
                    `uvm_error(get_type_name(), "Error window randomization failed")
                send_on(p_sequencer.mem_sqr, it);
                resp = (resp == AXI_SLVERR) ? AXI_DECERR : AXI_SLVERR;
            end
        endtask:body

    endclass:soc_error_vseq

endpackage:soc_seq_pkg

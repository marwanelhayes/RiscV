// Used by uart_test_pkg.
package uart_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import apb_item_pkg::*;
    import uart_line_item_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_env and the UART virtual sequences: one handle per active agent.
    class uart_vsequencer extends base_vsequencer;

        `uvm_component_utils(uart_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "uart_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(apb_item) apb_sqr;
        uvm_sequencer #(uart_line_item) line_sqr;

    endclass:uart_vsequencer

    // Used by uart_test_pkg as the sequence parameter of uart_test.
    class uart_vseq extends base_vseq #(uart_vsequencer);

        `uvm_object_utils(uart_vseq)

        // Creates the sequence with its name and 20000 transfers.
        function new (string name = "uart_vseq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        bit traffic_done;

        // Sends one received byte after the given number of cycles.
        task rx_byte (int unsigned delay = 0);
            uart_line_item it = uart_line_item::type_id::create("it");
            if(!it.randomize())
                `uvm_error(get_type_name(), "Byte randomization failed")
            it.Delay = delay;
            send_on(p_sequencer.line_sqr, it);
        endtask:rx_byte

        // Sends one transfer of the given kind with the DLAB and IER overrides (-1 = random), or with a byte in its access phase.
        task send (uart_kind_t k, int dlab = -1, int ier = -1, bit rx = 0);
            uart_xfer it = uart_xfer::type_id::create("it");
            if(!it.randomize() with {kind == k; Gap == 0;
                                     if(dlab >= 0) PWData[31] == dlab[0];
                                     if(ier >= 0) PWData[11:8] == ier[3:0];})
                `uvm_error(get_type_name(), "Item randomization failed")
            fork
                if(rx)
                    rx_byte(1);
                send_on(p_sequencer.apb_sqr, it);
            join
        endtask:send

        // Sends one single-register transfer of the given kind to a chosen offset with a chosen byte, or with a byte in its access phase.
        task reg_xfer (uart_kind_t k, bit [2:0] addr, bit [7:0] data = 8'h00, bit rx = 0);
            uart_xfer it;
            it = uart_xfer::type_id::create("it");
            if(!it.randomize() with {kind == k; PAddr == addr; PWData == {4{data}}; Gap == 0;})
                `uvm_error(get_type_name(), "Item randomization failed")
            fork
                if(rx)
                    rx_byte(1);
                send_on(p_sequencer.apb_sqr, it);
            join
        endtask:reg_xfer

        // Sends one word write at offset 0 or 4 with the given data and strobes.
        task word_write (bit [2:0] addr, bit [31:0] data, bit [3:0] strb);
            uart_xfer it;
            it = uart_xfer::type_id::create("it");
            if(!it.randomize() with {kind == K_WORD; PWrite == 1'b1; PAddr == addr; PWData == data; PStrb == strb; Gap == 0;})
                `uvm_error(get_type_name(), "Item randomization failed")
            send_on(p_sequencer.apb_sqr, it);
        endtask:word_write

        // Turns loopback and DLAB off and sets the FIFO enable, leaving the receiver and the line status empty and no interrupt enabled.
        task setup (bit fifo);
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
            reg_xfer(K_REG_WR, 3'd3, 8'h00);
            reg_xfer(K_REG_WR, 3'd1, 8'h00);
            reg_xfer(K_REG_WR, 3'd2, 8'h00);
            reg_xfer(K_REG_WR, 3'd2, 8'h07);
            if(!fifo)
                reg_xfer(K_REG_WR, 3'd2, 8'h00);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd6);
        endtask:setup

        // Sends random transfers, sometimes with a short reset that starts in the setup phase.
        task random_transfers ();
            uart_xfer it;
            repeat(num_items)
            begin
                it = uart_xfer::type_id::create("it");
                if(!it.randomize())
                    `uvm_error(get_type_name(), "Item randomization failed")
                fork
                    if($urandom_range(0, 500) == 0)
                        reset();
                    send_on(p_sequencer.apb_sqr, it);
                join
            end
            traffic_done = 1;
        endtask:random_transfers

        // Sends received bytes at random times until the transfers are done.
        task random_bytes ();
            uart_line_item it;
            while(!traffic_done)
            begin
                it = uart_line_item::type_id::create("it");
                if(!it.randomize())
                    `uvm_error(get_type_name(), "Byte randomization failed")
                send_on(p_sequencer.line_sqr, it);
            end
        endtask:random_bytes

        // Runs random transfers beside random received bytes, then the RX FIFO fill and drain phases.
        virtual task body ();
            fork
                random_transfers();
                random_bytes();
            join
            setup(1);
            send(K_IER_WR, -1, 4'h3);
            repeat(UART_RX_DEPTH + 4) rx_byte();
            send(K_LSR_RD);
            send(K_IIR_RD);
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
            send(K_IIR_RD);
            send(K_IIR_RD);
            repeat(3 * UART_RX_DEPTH)
            begin
                rx_byte();
                rx_byte();
                send(K_RBR_RD);
            end
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
            repeat(UART_RX_DEPTH) rx_byte();
            send(K_RBR_RD, -1, -1, 1);
            send(K_RBR_RD, -1, -1, 1);
            send(K_RBR_RD);
            send(K_RBR_RD, -1, -1, 1);
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
        endtask:body

    endclass:uart_vseq

    // Used by uart_test_pkg as the drain sequence of uart_test.
    class uart_drain_vseq extends uart_vseq;

        `uvm_object_utils(uart_drain_vseq)

        // Creates the drain sequence with its name.
        function new (string name = "uart_drain_vseq");
            super.new(name);
        endfunction:new

        // Leaves the UART with an empty RX FIFO by reading it with DLAB off.
        virtual task body ();
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
            send(K_LCR_WR, 0);
            repeat(UART_RX_DEPTH + 1) send(K_RBR_RD);
            idle(3);
        endtask:body

    endclass:uart_drain_vseq

    // Used by uart_test_pkg as the directed sequence run after the drain sequence.
    class uart_directed_vseq extends uart_vseq;

        `uvm_object_utils(uart_directed_vseq)

        // Creates the directed sequence with its name.
        function new (string name = "uart_directed_vseq");
            super.new(name);
        endfunction:new

        // Clears the transmit-empty interrupt by reading IIR and re-arms it by writing THR, alone and behind RX data.
        task thre_rearm ();
            setup(1);
            send(K_IER_WR, -1, 4'h2);
            repeat(2)
            begin
                send(K_THR_WR);
                send(K_IIR_RD);
                send(K_IIR_RD);
            end
            send(K_IER_WR, -1, 4'h3);
            rx_byte();
            send(K_THR_WR);
            send(K_IIR_RD);
            send(K_RBR_RD);
            send(K_IIR_RD);
            send(K_IIR_RD);
        endtask:thre_rearm

        // Writes two patterns to every offset and reads every offset back with DLAB clear and set.
        task reg_values ();
            bit [7:0] pattern [2] = '{8'hA5, 8'h5A};
            for(int dlab = 0; dlab < 2; dlab++)
            begin
                foreach(pattern[p])
                begin
                    reg_xfer(K_REG_WR, 3'd3, {dlab[0], pattern[p][6:0]});
                    for(int a = 0; a < 8; a++)
                    begin
                        if(a != 3)
                            reg_xfer(K_REG_WR, a[2:0], pattern[p]);
                    end
                    for(int a = 0; a < 8; a++)
                        reg_xfer(K_REG_RD, a[2:0]);
                end
            end
            reg_xfer(K_REG_WR, 3'd3, 8'h00);
            reg_xfer(K_REG_WR, 3'd1, 8'h00);
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
        endtask:reg_values

        // Overruns the full RX FIFO, reads and clears the overrun flag, and checks its interrupt with the FIFO enable off and on.
        task overrun ();
            send(K_LCR_WR, 0);
            for(int fifo = 0; fifo < 2; fifo++)
            begin
                reg_xfer(K_REG_WR, 3'd2, 8'(fifo));
                send(K_IER_WR, -1, 4'h0);
                repeat(UART_RX_DEPTH) rx_byte();
                send(K_LSR_RD);
                rx_byte();
                send(K_IIR_RD);
                send(K_LSR_RD);
                send(K_LSR_RD);
                send(K_IER_WR, -1, 4'h7);
                send(K_THR_WR);
                rx_byte();
                send(K_IIR_RD);
                send(K_LSR_RD, -1, -1, 1);
                send(K_IIR_RD);
                repeat(UART_RX_DEPTH) send(K_RBR_RD);
                send(K_IIR_RD);
                send(K_LSR_RD);
                send(K_IIR_RD);
                send(K_IIR_RD);
                send(K_LSR_RD);
            end
            send(K_IER_WR, -1, 4'h0);
        endtask:overrun

        // Clears the FIFO with FCR1, keeps the overrun flag and a byte of the clearing cycle, and ignores FCR1 without FCR0.
        task fcr_clear ();
            setup(1);
            repeat(3) rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h01);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_WR, 3'd2, 8'h03);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            repeat(UART_RX_DEPTH + 1) rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h03);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd5);
            repeat(3) rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h03, 1);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            reg_xfer(K_REG_RD, 3'd5);
            setup(0);
            rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h02);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
        endtask:fcr_clear

        // Clears the received data on each change of FCR0, alone and with a byte in the same cycle.
        task fcr0_toggle ();
            setup(1);
            repeat(3) rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h00);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd2);
            rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h01);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd2);
            repeat(UART_RX_DEPTH) rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h00, 1);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            rx_byte();
            reg_xfer(K_REG_WR, 3'd2, 8'h01, 1);
            reg_xfer(K_REG_RD, 3'd0);
            reg_xfer(K_REG_RD, 3'd5);
        endtask:fcr0_toggle

        // Overwrites the single receive register on overrun, and takes a byte in the cycle of an RBR read in both modes.
        task single_register ();
            setup(0);
            reg_xfer(K_REG_WR, 3'd1, 8'h04);
            rx_byte();
            reg_xfer(K_REG_RD, 3'd5);
            rx_byte();
            reg_xfer(K_REG_RD, 3'd2);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            reg_xfer(K_REG_RD, 3'd5);
            rx_byte();
            reg_xfer(K_REG_RD, 3'd0, 8'h00, 1);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            setup(1);
            repeat(UART_RX_DEPTH) rx_byte();
            reg_xfer(K_REG_RD, 3'd0, 8'h00, 1);
            reg_xfer(K_REG_RD, 3'd5);
            repeat(UART_RX_DEPTH + 1) reg_xfer(K_REG_RD, 3'd0);
        endtask:single_register

        // Writes ones to the reserved MCR bits and reads them back as zero.
        task mcr_reserved ();
            setup(1);
            reg_xfer(K_REG_WR, 3'd4, 8'hC0);
            reg_xfer(K_REG_RD, 3'd4);
            reg_xfer(K_REG_WR, 3'd4, 8'h6F);
            reg_xfer(K_REG_RD, 3'd4);
            reg_xfer(K_REG_WR, 3'd4, 8'hBF);
            reg_xfer(K_REG_RD, 3'd4);
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
        endtask:mcr_reserved

        // Receives the transmit bytes in loopback, ignores the line, and overruns, interrupts and clears through the same receive path.
        task loopback_data ();
            setup(1);
            reg_xfer(K_REG_WR, 3'd4, 8'h10);
            reg_xfer(K_REG_WR, 3'd1, 8'h07);
            rx_byte();
            reg_xfer(K_REG_RD, 3'd5);
            repeat(3) reg_xfer(K_REG_WR, 3'd0, 8'($urandom));
            reg_xfer(K_REG_RD, 3'd2);
            repeat(4) reg_xfer(K_REG_RD, 3'd0);
            reg_xfer(K_REG_RD, 3'd2);
            repeat(UART_RX_DEPTH + 1) reg_xfer(K_REG_WR, 3'd0, 8'($urandom));
            reg_xfer(K_REG_RD, 3'd2);
            reg_xfer(K_REG_RD, 3'd5);
            word_write(3'd0, 32'h0003_005C, 4'h5);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0, 8'h00, 1);
            reg_xfer(K_REG_WR, 3'd2, 8'h00);
            repeat(2) reg_xfer(K_REG_WR, 3'd0, 8'($urandom));
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_RD, 3'd0);
            reg_xfer(K_REG_RD, 3'd5);
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
            reg_xfer(K_REG_WR, 3'd1, 8'h00);
        endtask:loopback_data

        // Loops the modem control outputs to the modem status, and checks the change bits, their interrupt and the read that clears them.
        task loopback_modem ();
            setup(1);
            reg_xfer(K_REG_WR, 3'd1, 8'h08);
            reg_xfer(K_REG_WR, 3'd4, 8'h10);
            reg_xfer(K_REG_RD, 3'd2);
            reg_xfer(K_REG_RD, 3'd4);
            reg_xfer(K_REG_RD, 3'd6);
            reg_xfer(K_REG_RD, 3'd2);
            reg_xfer(K_REG_RD, 3'd6);
            for(int v = 1; v < 32; v++)
            begin
                reg_xfer(K_REG_WR, 3'd4, {3'b000, 1'b1, v[3:0]});
                reg_xfer(K_REG_RD, 3'd2);
                reg_xfer(K_REG_RD, 3'd6);
            end
            reg_xfer(K_REG_WR, 3'd4, 8'h1F);
            reg_xfer(K_REG_WR, 3'd4, 8'h10);
            reg_xfer(K_REG_WR, 3'd4, 8'h1F);
            reg_xfer(K_REG_WR, 3'd4, 8'h10);
            reg_xfer(K_REG_RD, 3'd4);
            reg_xfer(K_REG_RD, 3'd2);
            reg_xfer(K_REG_RD, 3'd6);
            reg_xfer(K_REG_WR, 3'd4, 8'h00);
            reg_xfer(K_REG_RD, 3'd6);
            reg_xfer(K_REG_WR, 3'd1, 8'h00);
        endtask:loopback_modem

        // Resets with received bytes stored, the transmit-empty interrupt pending and DLAB set, alone and during a read, then reads every register.
        task reset_active ();
            for(int in_read = 0; in_read < 2; in_read++)
            begin
                setup(1);
                reg_xfer(K_REG_WR, 3'd1, 8'h02);
                reg_xfer(K_REG_WR, 3'd0, 8'hC3);
                repeat(3) rx_byte();
                reg_xfer(K_REG_WR, 3'd7, 8'hA5);
                reg_xfer(K_REG_WR, 3'd4, 8'h0B);
                reg_xfer(K_REG_WR, 3'd3, 8'h9B);
                reg_xfer(K_REG_WR, 3'd0, 8'h5A);
                reg_xfer(K_REG_WR, 3'd1, 8'h3C);
                fork
                    reset(2);
                    if(in_read == 1)
                        reg_xfer(K_REG_RD, 3'd0);
                join
                for(int a = 0; a < 8; a++)
                    reg_xfer(K_REG_RD, a[2:0]);
                reg_xfer(K_REG_WR, 3'd3, 8'h80);
                reg_xfer(K_REG_RD, 3'd0);
                reg_xfer(K_REG_RD, 3'd1);
                reg_xfer(K_REG_WR, 3'd3, 8'h00);
                rx_byte();
                reg_xfer(K_REG_RD, 3'd0);
            end
        endtask:reset_active

        // Runs the named directed groups on an empty RX FIFO.
        virtual task body ();
            thre_rearm();
            `uvm_info("DIRECTED", "DIRECTED uart_thre_rearm", UVM_LOW)
            reg_values();
            `uvm_info("DIRECTED", "DIRECTED uart_reg_values", UVM_LOW)
            overrun();
            `uvm_info("DIRECTED", "DIRECTED uart_overrun", UVM_LOW)
            fcr_clear();
            `uvm_info("DIRECTED", "DIRECTED uart_fcr_clear", UVM_LOW)
            fcr0_toggle();
            `uvm_info("DIRECTED", "DIRECTED uart_fcr0_toggle", UVM_LOW)
            single_register();
            `uvm_info("DIRECTED", "DIRECTED uart_single_register", UVM_LOW)
            mcr_reserved();
            `uvm_info("DIRECTED", "DIRECTED uart_mcr_reserved", UVM_LOW)
            loopback_data();
            `uvm_info("DIRECTED", "DIRECTED uart_loopback_data", UVM_LOW)
            loopback_modem();
            `uvm_info("DIRECTED", "DIRECTED uart_loopback_modem", UVM_LOW)
            reset_active();
            `uvm_info("DIRECTED", "DIRECTED uart_reset_active", UVM_LOW)
            idle(3);
        endtask:body

    endclass:uart_directed_vseq

endpackage:uart_seq_pkg

// Used by uart_test_pkg.
package uart_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_seq and uart_drain_seq in this package as their base.
    class uart_base_seq extends base_seq #(uart_item);

        `uvm_object_utils(uart_base_seq)

        // Creates the base sequence with its name.
        function new (string name = "uart_base_seq");
            super.new(name);
        endfunction:new

        bit no_rx;

        // Sends one item of the given kind with the DLAB, IER and RX overrides (-1 = random).
        task send (uart_kind_t k, int dlab = -1, int ier = -1, int rx = -1);
            uart_item it;
            it = uart_item::type_id::create("it");
            start_item(it);
            if(!it.randomize() with {kind == k; rst == 1'b1;
                                     if(dlab >= 0) PWData[31] == dlab[0];
                                     if(ier >= 0) PWData[11:8] == ier[3:0];
                                     if(rx >= 0) RxValid == rx[0];
                                     if(rx < 0 && no_rx && k != K_RX) RxValid == 1'b0;})
                `uvm_error(get_type_name(), "Item randomization failed")
            finish_item(it);
        endtask:send

    endclass:uart_base_seq

    // Used by uart_test_pkg as the sequence parameter of uart_test.
    class uart_seq extends uart_base_seq;

        `uvm_object_utils(uart_seq)

        // Creates the sequence with its name and 20000 items.
        function new (string name = "uart_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        // Runs random traffic, then the RX FIFO fill and drain phases.
        virtual task body ();
            super.body();
            no_rx = 1'b1;
            send(K_LCR_WR, 0);
            send(K_IER_WR, -1, 4'h3);
            repeat(UART_RX_DEPTH + 4) send(K_RX);
            send(K_LSR_RD);
            send(K_IIR_RD);
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
            send(K_IIR_RD);
            send(K_IIR_RD);
            repeat(3 * UART_RX_DEPTH)
            begin
                send(K_RX);
                send(K_RX);
                send(K_RBR_RD);
            end
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
            repeat(UART_RX_DEPTH) send(K_RX);
            send(K_RBR_RD, -1, -1, 1);
            send(K_RBR_RD, -1, -1, 1);
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
        endtask:body

    endclass:uart_seq

    // Used by uart_test_pkg as the drain sequence of uart_test.
    class uart_drain_seq extends uart_base_seq;

        `uvm_object_utils(uart_drain_seq)

        // Creates the drain sequence with its name and no items.
        function new (string name = "uart_drain_seq");
            super.new(name);
            num_items = 0;
        endfunction:new

        // Leaves the UART with an empty RX FIFO by reading it with DLAB off.
        virtual task body ();
            no_rx = 1'b1;
            send(K_LCR_WR, 0);
            repeat(UART_RX_DEPTH + 1) send(K_RBR_RD);
            repeat(3) send(K_IDLE);
        endtask:body

    endclass:uart_drain_seq

endpackage:uart_seq_pkg

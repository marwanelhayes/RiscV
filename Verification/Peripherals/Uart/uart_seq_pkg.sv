// =============================================================================
// uart_seq_pkg.sv
// -----------------------------------------------------------------------------
// UART sequences.
//
// uart_seq: 20000 random items (item constraints), then the directed RX FIFO
//   phases: fill past UART_RX_DEPTH (dropped bytes), drain with reads past empty,
//   bursts that outpace the reads, with IER set so the interrupt follows, and a pop
//   with an RX byte arriving at a full and at a nearly full FIFO.
// uart_drain_seq: DLAB off, read the FIFO empty, idle cycles (no RX); run at
//   the end so the byte-stream check can demand an empty FIFO.
// uart_base_seq holds the one helper both use: send one item of a given kind.
// =============================================================================
package uart_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // =========================================================================
    // uart_base_seq: send one directed item
    // =========================================================================
    class uart_base_seq extends base_seq #(uart_item);

        `uvm_object_utils(uart_base_seq)

        function new (string name = "uart_base_seq");
            super.new(name);
        endfunction:new

        bit no_rx;                      // directed items carry no RX byte (K_RX excepted)

        // dlab: LCR bit 7 (-1 = random); ier: IER[3:0] (-1 = random); rx: RxValid (-1 = per kind)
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

    // =========================================================================
    // uart_seq: random traffic, then the RX FIFO fill / drain phases
    // =========================================================================
    class uart_seq extends uart_base_seq;

        `uvm_object_utils(uart_seq)

        function new (string name = "uart_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        virtual task body ();
            super.body();
            no_rx = 1'b1;
            send(K_LCR_WR, 0);
            send(K_IER_WR, -1, 4'h3);
            repeat(UART_RX_DEPTH + 4) send(K_RX);                   // full FIFO, 4 bytes dropped
            send(K_LSR_RD);
            send(K_IIR_RD);
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);               // empty, then reads at empty
            send(K_IIR_RD);
            send(K_IIR_RD);
            repeat(3 * UART_RX_DEPTH)                               // two bytes in per read: fills up
            begin
                send(K_RX);
                send(K_RX);
                send(K_RBR_RD);
            end
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
            repeat(UART_RX_DEPTH) send(K_RX);                       // full again
            send(K_RBR_RD, -1, -1, 1);                              // pop with a byte arriving at full: dropped
            send(K_RBR_RD, -1, -1, 1);                              // pop with a byte arriving at count 15: kept
            repeat(UART_RX_DEPTH + 2) send(K_RBR_RD);
        endtask:body

    endclass:uart_seq

    // =========================================================================
    // uart_drain_seq: leave the UART with an empty RX FIFO
    // =========================================================================
    class uart_drain_seq extends uart_base_seq;

        `uvm_object_utils(uart_drain_seq)

        function new (string name = "uart_drain_seq");
            super.new(name);
            num_items = 0;
        endfunction:new

        virtual task body ();
            no_rx = 1'b1;
            send(K_LCR_WR, 0);
            repeat(UART_RX_DEPTH + 1) send(K_RBR_RD);
            repeat(3) send(K_IDLE);
        endtask:body

    endclass:uart_drain_seq

endpackage:uart_seq_pkg

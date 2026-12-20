// Used by plic_test_pkg.
package plic_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_test_pkg as the reset sequence of plic_test.
    class plic_reset_seq extends base_seq #(plic_item);

        `uvm_object_utils(plic_reset_seq)

        // Creates the reset sequence with its name and one item.
        function new (string name = "plic_reset_seq");
            super.new(name);
            num_items = 1;
        endfunction:new

        // Randomizes one reset item with no interrupt sources.
        virtual function bit randomize_item ();
            return item.randomize() with {rst == 1'b0; Kind == K_LEVEL; IrqSources == '0;};
        endfunction:randomize_item

    endclass:plic_reset_seq

    // Used by plic_test_pkg as the sequence parameter of plic_test.
    class plic_seq extends base_seq #(plic_item);

        `uvm_object_utils(plic_seq)

        bit [PLIC_SOURCES:1] irq;
        bit [4:0]            last_claim [2];

        // Creates the sequence with its name and 12000 items.
        function new (string name = "plic_seq");
            super.new(name);
            num_items = 12000;
        endfunction:new

        // Sends one item of the given kind with its fields.
        task send (plic_kind_t k, bit c = 0, bit [4:0] s = 1, bit [31:0] d = 0, bit [1:0] sel = 0, bit [3:0] strb = 4'hF);
            item.ClaimedId0 = last_claim[0];
            item.ClaimedId1 = last_claim[1];
            start_item(item);
            if (!item.randomize() with {Kind == k; Ctx == c; Src == s; PWData == d; RdSel == sel; rst == 1'b1;
                                        IrqSources == irq; (PWrite -> PStrb == strb);})
                `uvm_error(get_type_name(), "Directed item randomization failed")
            finish_item(item);
            if (k == K_CLAIM && item.PRData[4:0] != 0)
                last_claim[c] = item.PRData[4:0];
        endtask:send

        // Writes the priority register of one source.
        task wr_prio (bit [4:0] s, bit [31:0] v);
            send(K_PRIORITY, 0, s, v);
        endtask:wr_prio

        // Writes the enable register of a context.
        task wr_en (bit c, bit [31:0] v);
            send(K_ENABLE, c, 1, v);
        endtask:wr_en

        // Writes the threshold register of a context.
        task wr_thr (bit c, bit [31:0] v);
            send(K_THRESHOLD, c, 1, v);
        endtask:wr_thr

        // Claims the highest pending interrupt of a context.
        task claim (bit c);
            send(K_CLAIM, c);
        endtask:claim

        // Writes the completion of an ID on a context.
        task complete (bit c, bit [4:0] id);
            item.ClaimedId0 = last_claim[0];
            item.ClaimedId1 = last_claim[1];
            start_item(item);
            if (!item.randomize() with {Kind == ((id == last_claim[c]) ? K_COMPLETE_RIGHT : K_COMPLETE_WRONG);
                                        Ctx == c; CompId == id; rst == 1'b1; IrqSources == irq; PStrb == 4'hF;})
                `uvm_error(get_type_name(), "Directed complete randomization failed")
            finish_item(item);
        endtask:complete

        // Drives the interrupt source levels.
        task level (bit [PLIC_SOURCES:1] v);
            irq = v;
            send(K_LEVEL);
        endtask:level

        // Holds the level inputs idle for n cycles.
        task idle (int n);
            repeat (n) send(K_LEVEL);
        endtask:idle

        // Reads back one register of the selected block.
        task rd (bit [1:0] sel, bit c, bit [4:0] s);
            send(K_READBACK, c, s, 0, sel);
        endtask:rd

        // Resets the DUT and the sequence's view of it.
        task reset_dut ();
            irq = '0;
            last_claim = '{0, 0};
            start_item(item);
            if (!item.randomize() with {rst == 1'b0; Kind == K_LEVEL; IrqSources == '0;})
                `uvm_error(get_type_name(), "Reset randomization failed")
            finish_item(item);
        endtask:reset_dut

        // Returns a one-hot source vector for the given source ID.
        function bit [PLIC_SOURCES:1] bit_of (int id);
            bit [PLIC_SOURCES:1] v = '0;
            v[id] = 1'b1;
            return v;
        endfunction:bit_of

        // Runs the directed scenarios for context c, with the other context at reset.
        task directed (bit c);
            reset_dut();
            claim(c);
            complete(c, 5);

            reset_dut();
            wr_prio(3, 4);
            wr_prio(7, 4);
            wr_en(c, (32'h1 << 3) | (32'h1 << 7));
            level(bit_of(3) | bit_of(7));
            idle(2);
            rd(1, c, 1);
            claim(c);
            claim(c);
            claim(c);
            idle(1);
            rd(1, c, 1);
            complete(c, 3);
            idle(2);
            rd(1, c, 1);
            claim(c);
            level('0);
            complete(c, 3);
            complete(c, 7);
            complete(c, 7);
            idle(2);
            claim(c);

            reset_dut();
            wr_prio(5, 3);
            wr_en(c, 32'h1 << 5);
            level(bit_of(5));
            idle(2);
            claim(c);
            complete(c, 9);
            complete(c, 0);
            complete(!c, 5);
            level('0);
            idle(1);
            level(bit_of(5));
            idle(2);
            rd(1, c, 1);
            complete(c, 5);
            idle(2);
            rd(1, c, 1);
            claim(c);

            reset_dut();
            wr_prio(2, 7);
            wr_prio(4, 0);
            wr_en(c, (32'h1 << 2) | (32'h1 << 4));
            wr_thr(c, 7);
            level(bit_of(2) | bit_of(4));
            idle(2);
            rd(3, c, 1);
            claim(c);
            claim(c);
            wr_thr(c, 6);
            level(bit_of(4));
            idle(2);
            wr_prio(4, 1);
            wr_thr(c, 0);
            idle(2);
            claim(c);

            reset_dut();
            wr_prio(6, 2);
            wr_prio(8, 2);
            wr_en(c, 32'h1 << 8);
            wr_en(!c, (32'h1 << 6) | (32'h1 << 8));
            level(bit_of(6) | bit_of(8));
            idle(2);
            claim(c);
            claim(c);
            claim(!c);
            claim(!c);
            complete(!c, 8);
            wr_thr(c, 7);
            wr_thr(!c, 0);
            idle(2);

            reset_dut();
            for (int id = 1; id <= PLIC_SOURCES; id++)
                wr_prio(id[4:0], 32'(id % 7) + 1);
            wr_en(c, 32'hFFFF_FFFF);
            level('1);
            idle(2);
            rd(1, c, 1);
            repeat (PLIC_SOURCES + 1)
                claim(c);
            level('0);
            for (int id = 1; id <= PLIC_SOURCES; id++)
                complete(c, id[4:0]);
            idle(2);
        endtask:directed

        // Runs routing and threshold scenarios with both contexts enabled.
        task routing ();
            reset_dut();
            wr_prio(10, 4);
            wr_en(0, 32'h1 << 10);
            wr_en(1, 32'h1 << 10);
            level(bit_of(10));
            idle(2);
            wr_thr(0, 7);
            idle(2);
            wr_thr(0, 0);
            wr_thr(1, 7);
            idle(2);
            wr_thr(1, 3);
            claim(1);
            claim(0);
            level('0);
            complete(1, 10);
            idle(2);
            wr_en(0, 0);
            wr_en(1, 0);
            rd(2, 0, 1);
            rd(2, 1, 1);
            rd(3, 0, 1);
            rd(3, 1, 1);
            rd(0, 0, 10);
        endtask:routing

        // Sends one random item from the constrained items.
        task random_item ();
            item.ClaimedId0 = last_claim[0];
            item.ClaimedId1 = last_claim[1];
            start_item(item);
            if (!item.randomize() with {(Kind != K_LEVEL) -> (IrqSources == irq);})
                `uvm_error(get_type_name(), "Item randomization failed")
            finish_item(item);
            if (!item.rst)
            begin
                last_claim = '{0, 0};
                irq = item.IrqSources;
            end
            else if (item.Kind == K_LEVEL)
                irq = item.IrqSources;
            else if (item.Kind == K_CLAIM && item.PRData[4:0] != 0)
                last_claim[item.Ctx] = item.PRData[4:0];
        endtask:random_item

        // Runs the directed scenarios, then random items.
        virtual task body ();
            item = plic_item::type_id::create("item");
            last_claim = '{0, 0};
            irq = '0;
            directed(0);
            directed(1);
            routing();
            reset_dut();
            repeat (num_items)
                random_item();
        endtask:body

    endclass:plic_seq

endpackage:plic_seq_pkg

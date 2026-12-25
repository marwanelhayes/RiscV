// Used by plic_test_pkg.
package plic_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import apb_item_pkg::*;
    import irq_item_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_env and the PLIC virtual sequences: one handle per active agent.
    class plic_vsequencer extends base_vsequencer;

        `uvm_component_utils(plic_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "plic_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(apb_item) apb_sqr;
        uvm_sequencer #(irq_item) irq_sqr;

    endclass:plic_vsequencer

    // Used by plic_test_pkg as the sequence parameter of plic_test.
    class plic_vseq extends base_vseq #(plic_vsequencer);

        `uvm_object_utils(plic_vseq)

        plic_xfer item;
        bit [4:0] last_claim [2];
        bit       traffic_done;

        // Creates the sequence with its name and 12000 transfers.
        function new (string name = "plic_vseq");
            super.new(name);
            num_items = 12000;
        endfunction:new

        // Creates the next transfer with the IDs that each context claimed last.
        function void new_item ();
            item = plic_xfer::type_id::create("item");
            item.ClaimedId0 = last_claim[0];
            item.ClaimedId1 = last_claim[1];
        endfunction:new_item

        // Sends the transfer and stores the ID of a claim.
        task send_item ();
            send_on(p_sequencer.apb_sqr, item);
            if (item.Kind == K_CLAIM && item.PRData[4:0] != 0)
                last_claim[item.Ctx] = item.PRData[4:0];
        endtask:send_item

        // Sends one transfer of the given kind with its fields.
        task send (plic_kind_t k, bit c = 0, bit [4:0] s = 1, bit [31:0] d = 0, bit [1:0] sel = 0, bit [3:0] strb = 4'hF);
            new_item();
            if (!item.randomize() with {Kind == k; Ctx == c; Src == s; PWData == d; RdSel == sel; Gap == 1; (PWrite -> PStrb == strb);})
                `uvm_error(get_type_name(), "Directed item randomization failed")
            send_item();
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
            new_item();
            if (!item.randomize() with {Kind == ((id == last_claim[c]) ? K_COMPLETE_RIGHT : K_COMPLETE_WRONG);
                                        Ctx == c; CompId == id; PStrb == 4'hF; Gap == 1;})
                `uvm_error(get_type_name(), "Directed complete randomization failed")
            send_item();
        endtask:complete

        // Drives the interrupt source levels and keeps them.
        task level (bit [PLIC_SOURCES:1] v);
            irq_item it = irq_item::type_id::create("it");
            it.Lines = {v, 1'b0};
            send_on(p_sequencer.irq_sqr, it);
        endtask:level

        // Reads back one register of the selected block.
        task rd (bit [1:0] sel, bit c, bit [4:0] s);
            send(K_READBACK, c, s, 0, sel);
        endtask:rd

        // Resets the DUT and the sequence's view of it.
        task reset_dut ();
            level('0);
            last_claim = '{0, 0};
            reset(1);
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

        // Sends one random transfer, or a short reset in the middle of the interrupt traffic.
        task random_item ();
            if ($urandom_range(0, 199) == 0)
            begin
                reset();
                last_claim = '{0, 0};
            end
            else
            begin
                new_item();
                if (!item.randomize())
                    `uvm_error(get_type_name(), "Item randomization failed")
                send_item();
            end
        endtask:random_item

        // Changes the interrupt lines at random times until the transfers are done.
        task random_lines ();
            irq_item it;
            while (!traffic_done)
            begin
                it = irq_item::type_id::create("it");
                if (!it.randomize())
                    `uvm_error(get_type_name(), "Interrupt randomization failed")
                send_on(p_sequencer.irq_sqr, it);
            end
        endtask:random_lines

        // Runs the directed scenarios, then random transfers beside random interrupt lines.
        virtual task body ();
            last_claim = '{0, 0};
            directed(0);
            directed(1);
            `uvm_info("DIRECTED", "DIRECTED plic_claim_complete", UVM_LOW)
            routing();
            `uvm_info("DIRECTED", "DIRECTED plic_routing", UVM_LOW)
            reset_dut();
            fork
                begin
                    repeat (num_items)
                        random_item();
                    traffic_done = 1;
                end
                random_lines();
            join
            level('0);
        endtask:body

    endclass:plic_vseq

    // Used by plic_test_pkg as the directed sequence run after the main sequence.
    class plic_directed_vseq extends plic_vseq;

        `uvm_object_utils(plic_directed_vseq)

        // Creates the sequence with its name.
        function new (string name = "plic_directed_vseq");
            super.new(name);
        endfunction:new

        // Writes a word with the given strobes to the complete register of a context.
        task complete_word (bit c, bit [31:0] d, bit [3:0] strb = 4'hF);
            new_item();
            if (!item.randomize() with {Kind == K_COMPLETE_WRONG; Ctx == c; PStrb == strb; Gap == 1;})
                `uvm_error(get_type_name(), "Directed complete randomization failed")
            item.PWData = d;
            send_item();
        endtask:complete_word

        // Completes a claimed source with bits above the ID field set and checks that it stays in flight.
        task complete_high_bits (bit c);
            reset_dut();
            wr_prio(5, 3);
            wr_en(c, 32'h1 << 5);
            level(bit_of(5));
            idle(2);
            claim(c);
            complete_word(c, 32'h0000_0025);
            complete_word(c, 32'h8000_0005);
            complete_word(c, 32'hFFFF_FFE5);
            complete_word(c, 32'h0000_0005, 4'hE);
            idle(2);
            rd(1, c, 1);
            claim(c);
            complete_word(c, 32'hFFFF_FF05, 4'h1);
            idle(2);
            rd(1, c, 1);
            claim(c);
            level('0);
            complete(c, 5);
            idle(1);
        endtask:complete_high_bits

        // Sends one transfer to an offset that has no register.
        task unmapped_xfer (bit wr, bit [PLIC_OFF_W-1:0] offset, bit [31:0] d);
            new_item();
            if (!item.randomize() with {Kind == K_UNMAPPED; PWrite == wr; PAddr == offset; PWData == d; Gap == 1; (PWrite -> PStrb == 4'hF);})
                `uvm_error(get_type_name(), "Directed unmapped randomization failed")
            send_item();
        endtask:unmapped_xfer

        // Reads or writes the pending register.
        task pending_xfer (bit wr, bit [31:0] d = 0);
            new_item();
            if (!item.randomize() with {Kind == K_READBACK; RdSel == 1; PWrite == wr; PWData == d; Gap == 1; (PWrite -> PStrb == 4'hF);})
                `uvm_error(get_type_name(), "Directed pending randomization failed")
            send_item();
        endtask:pending_xfer

        // Reads the registers of source s and of both contexts.
        task read_state (bit [4:0] s);
            rd(0, 0, s);
            pending_xfer(0);
            for (int c = 0; c < 2; c++)
            begin
                rd(2, c[0], 1);
                rd(3, c[0], 1);
            end
        endtask:read_state

        // Gives every register a value that is not its reset value, with source 3 in flight on context c and source 5 pending.
        task busy_state (bit c);
            wr_prio(3, 7);
            wr_prio(5, 6);
            wr_en(c, (32'h1 << 3) | (32'h1 << 5));
            wr_en(!c, 32'hFFFF_FFFE);
            wr_thr(!c, 5);
            level(bit_of(3) | bit_of(5));
            idle(2);
            claim(c);
            wr_thr(c, 3);
            pending_xfer(0);
        endtask:busy_state

        // Writes every offset without a register and checks that it reads zero and that no register changed.
        task unmapped ();
            bit [PLIC_OFF_W-1:0] offset [9] = '{26'h0, 26'h80, 26'h1004, 26'h2004, 26'h2100, 26'h200008, 26'h201008, 26'h202000, 26'h3FFFFFC};
            reset_dut();
            busy_state(0);
            foreach (offset[i])
            begin
                unmapped_xfer(1, offset[i], 32'hFFFF_FFFF);
                unmapped_xfer(0, offset[i], 0);
                read_state(5);
            end
        endtask:unmapped

        // Writes zeros and ones to the pending register while one source is pending, then claims that source only.
        task pending_read_only ();
            reset_dut();
            wr_prio(5, 3);
            wr_en(0, 32'hFFFF_FFFE);
            level(bit_of(5));
            idle(2);
            pending_xfer(0);
            pending_xfer(1, 32'h0);
            pending_xfer(0);
            pending_xfer(1, 32'hFFFF_FFFF);
            pending_xfer(0);
            claim(0);
            claim(0);
            level('0);
            complete(0, 5);
            idle(1);
        endtask:pending_read_only

        // Writes each priority value with the upper bits clear and set to the first and the last source.
        task priority_values ();
            bit [4:0] source [2] = '{5'd1, 5'(PLIC_SOURCES)};
            reset_dut();
            foreach (source[i])
            begin
                for (int v = 0; v < 8; v++)
                begin
                    wr_prio(source[i], 32'(v));
                    rd(0, 0, source[i]);
                    wr_prio(source[i], 32'hFFFF_FFF8 | 32'(7 - v));
                    rd(0, 0, source[i]);
                end
            end
        endtask:priority_values

        // Toggles several lines while their sources are pending and while they are in flight, and completes with the line low and high.
        task line_toggle (bit c);
            bit [PLIC_SOURCES:1] lines = bit_of(2) | bit_of(9) | bit_of(PLIC_SOURCES);
            reset_dut();
            wr_prio(2, 5);
            wr_prio(9, 4);
            wr_prio(5'(PLIC_SOURCES), 3);
            wr_en(c, 32'hFFFF_FFFE);
            level(lines);
            idle(2);
            repeat (3)
            begin
                level('0);
                idle(2);
                pending_xfer(0);
                level(lines);
                idle(2);
                pending_xfer(0);
            end
            repeat (3)
                claim(c);
            repeat (3)
            begin
                level('0);
                idle(2);
                pending_xfer(0);
                level(lines);
                idle(2);
                pending_xfer(0);
            end
            level(bit_of(9));
            idle(1);
            complete(c, 2);
            complete(c, 9);
            complete(c, 5'(PLIC_SOURCES));
            idle(2);
            pending_xfer(0);
            claim(c);
            claim(c);
            level('0);
            complete(c, 9);
            idle(1);
        endtask:line_toggle

        // Resets with a source pending, one in flight and, when chosen, a claim in progress, with the lines low or still high after it.
        task reset_active (bit c, bit in_claim, bit lines_high);
            reset_dut();
            busy_state(c);
            if (!lines_high)
                level('0);
            fork
                reset(2);
                if (in_claim)
                    claim(c);
            join
            last_claim = '{0, 0};
            read_state(3);
            read_state(5);
            claim(c);
            claim(!c);
            wr_prio(3, 1);
            wr_en(c, 32'h1 << 3);
            idle(2);
            claim(c);
            level('0);
            complete(c, 3);
            idle(1);
        endtask:reset_active

        // Runs the named directed groups on both contexts.
        virtual task body ();
            last_claim = '{0, 0};
            complete_high_bits(0);
            complete_high_bits(1);
            `uvm_info("DIRECTED", "DIRECTED plic_complete_high_bits", UVM_LOW)
            unmapped();
            `uvm_info("DIRECTED", "DIRECTED plic_unmapped", UVM_LOW)
            pending_read_only();
            `uvm_info("DIRECTED", "DIRECTED plic_pending_read_only", UVM_LOW)
            priority_values();
            `uvm_info("DIRECTED", "DIRECTED plic_priority_values", UVM_LOW)
            line_toggle(0);
            line_toggle(1);
            `uvm_info("DIRECTED", "DIRECTED plic_line_toggle", UVM_LOW)
            for (int v = 0; v < 8; v++)
                reset_active(v[0], v[1], v[2]);
            `uvm_info("DIRECTED", "DIRECTED plic_reset_active", UVM_LOW)
        endtask:body

    endclass:plic_directed_vseq

endpackage:plic_seq_pkg

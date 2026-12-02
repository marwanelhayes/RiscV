// =============================================================================
// plic_seq_pkg.sv
// -----------------------------------------------------------------------------
// PLIC sequences.
//
// plic_seq: directed scenarios from the PLIC spec text (run once per context),
// then random items. The directed part only stimulates; the predictor decides
// every expected value.
//   - claim with nothing pending returns 0
//   - two sources with equal priority: the lowest ID is claimed first
//   - complete with a wrong ID (not claimed, 0, not enabled for that context) is ignored
//   - threshold = max: no EIP, the claim still returns the source
//   - level held across complete: the source pends again
//   - in flight blocks a new pending until complete
//   - priority 0 never interrupts; a source enabled for one context only
//   - all 31 sources claimed in priority order
// plic_reset_seq: one reset item.
// =============================================================================
package plic_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_reset_seq: reset the DUT once
    // =========================================================================
    class plic_reset_seq extends base_seq #(plic_item);

        `uvm_object_utils(plic_reset_seq)

        function new (string name = "plic_reset_seq");
            super.new(name);
            num_items = 1;
        endfunction:new

        virtual function bit randomize_item ();
            return item.randomize() with {rst == 1'b0; Kind == K_LEVEL; IrqSources == '0;};
        endfunction:randomize_item

    endclass:plic_reset_seq

    // =========================================================================
    // plic_seq: directed scenarios, then random items
    // =========================================================================
    class plic_seq extends base_seq #(plic_item);

        `uvm_object_utils(plic_seq)

        bit [PLIC_SOURCES:1] irq;               // line levels currently driven
        bit [4:0]            last_claim [2];    // last ID claimed per context

        function new (string name = "plic_seq");
            super.new(name);
            num_items = 12000;
        endfunction:new

        // ─── One item ────────────────────────────────────────────────────────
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

        task wr_prio (bit [4:0] s, bit [31:0] v);
            send(K_PRIORITY, 0, s, v);
        endtask:wr_prio

        task wr_en (bit c, bit [31:0] v);
            send(K_ENABLE, c, 1, v);
        endtask:wr_en

        task wr_thr (bit c, bit [31:0] v);
            send(K_THRESHOLD, c, 1, v);
        endtask:wr_thr

        task claim (bit c);
            send(K_CLAIM, c);
        endtask:claim

        // Right when the ID is the last nonzero ID claimed on this context
        task complete (bit c, bit [4:0] id);
            item.ClaimedId0 = last_claim[0];
            item.ClaimedId1 = last_claim[1];
            start_item(item);
            if (!item.randomize() with {Kind == ((id == last_claim[c]) ? K_COMPLETE_RIGHT : K_COMPLETE_WRONG);
                                        Ctx == c; CompId == id; rst == 1'b1; IrqSources == irq; PStrb == 4'hF;})
                `uvm_error(get_type_name(), "Directed complete randomization failed")
            finish_item(item);
        endtask:complete

        task level (bit [PLIC_SOURCES:1] v);
            irq = v;
            send(K_LEVEL);
        endtask:level

        task idle (int n);
            repeat (n) send(K_LEVEL);
        endtask:idle

        task rd (bit [1:0] sel, bit c, bit [4:0] s);
            send(K_READBACK, c, s, 0, sel);
        endtask:rd

        // Reset the DUT and the sequence's view of it
        task reset_dut ();
            irq = '0;
            last_claim = '{0, 0};
            start_item(item);
            if (!item.randomize() with {rst == 1'b0; Kind == K_LEVEL; IrqSources == '0;})
                `uvm_error(get_type_name(), "Reset randomization failed")
            finish_item(item);
        endtask:reset_dut

        function bit [PLIC_SOURCES:1] bit_of (int id);
            bit [PLIC_SOURCES:1] v = '0;
            v[id] = 1'b1;
            return v;
        endfunction:bit_of

        // ─── Directed scenarios, for context c (the other context stays at reset) ──
        task directed (bit c);
            // Claim with nothing pending returns 0; complete with nothing in flight changes nothing
            reset_dut();
            claim(c);
            complete(c, 5);

            // Two sources, equal priority: lowest ID first; level held across complete re-pends
            reset_dut();
            wr_prio(3, 4);
            wr_prio(7, 4);
            wr_en(c, (32'h1 << 3) | (32'h1 << 7));
            level(bit_of(3) | bit_of(7));
            idle(2);
            rd(1, c, 1);
            claim(c);
            claim(c);
            claim(c);                               // both in flight: 0
            idle(1);                                // in flight blocks a new pending
            rd(1, c, 1);
            complete(c, 3);                         // level still high: pends again
            idle(2);
            rd(1, c, 1);
            claim(c);
            level('0);
            complete(c, 3);
            complete(c, 7);
            complete(c, 7);                         // enabled but no longer in flight: no change
            idle(2);
            claim(c);

            // Complete with a wrong ID is ignored; a source stays in flight until the right complete
            reset_dut();
            wr_prio(5, 3);
            wr_en(c, 32'h1 << 5);
            level(bit_of(5));
            idle(2);
            claim(c);
            complete(c, 9);                         // not claimed
            complete(c, 0);                         // ID 0
            complete(!c, 5);                        // not enabled for the other context
            level('0);
            idle(1);
            level(bit_of(5));                       // line toggles while in flight
            idle(2);
            rd(1, c, 1);                            // still not pending
            complete(c, 5);                         // right ID: released, level high: pends again
            idle(2);
            rd(1, c, 1);
            claim(c);

            // Threshold = max: no EIP, claim still works; priority 0 never interrupts or claims
            reset_dut();
            wr_prio(2, 7);
            wr_prio(4, 0);
            wr_en(c, (32'h1 << 2) | (32'h1 << 4));
            wr_thr(c, 7);
            level(bit_of(2) | bit_of(4));
            idle(2);
            rd(3, c, 1);
            claim(c);                               // source 2 despite threshold 7
            claim(c);                               // source 4 has priority 0: 0
            wr_thr(c, 6);
            level(bit_of(4));
            idle(2);
            wr_prio(4, 1);
            wr_thr(c, 0);
            idle(2);
            claim(c);

            // A source disabled for the context is not claimable; both contexts enabled
            reset_dut();
            wr_prio(6, 2);
            wr_prio(8, 2);
            wr_en(c, 32'h1 << 8);
            wr_en(!c, (32'h1 << 6) | (32'h1 << 8));
            level(bit_of(6) | bit_of(8));
            idle(2);
            claim(c);                               // 8
            claim(c);                               // 6 is not enabled here: 0
            claim(!c);                              // 6
            claim(!c);                              // 8 already in flight: 0
            complete(!c, 8);                        // not the claimer, but enabled: releases
            wr_thr(c, 7);
            wr_thr(!c, 0);
            idle(2);

            // All sources, priorities 1..7 repeating, claimed in priority order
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

        // Both contexts together: routing and thresholds decide which output rises
        task routing ();
            reset_dut();
            wr_prio(10, 4);
            wr_en(0, 32'h1 << 10);
            wr_en(1, 32'h1 << 10);
            level(bit_of(10));
            idle(2);
            wr_thr(0, 7);                           // only SExtIrq
            idle(2);
            wr_thr(0, 0);
            wr_thr(1, 7);                           // only MExtIrq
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

        // ─── Random items ────────────────────────────────────────────────────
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

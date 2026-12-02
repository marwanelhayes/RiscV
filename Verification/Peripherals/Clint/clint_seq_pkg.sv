// =============================================================================
// clint_seq_pkg.sv
// -----------------------------------------------------------------------------
// CLINT sequence: a mix of scenarios, each a few APB transfers.
//   - cmp_update: the ACLINT safe 64-bit mtimecmp update (hi = ~0, lo, hi) with
//     the new value a few ticks around the current mtime, so MTimerIrq rises and falls
//   - time_wrap: mtime lo written just below 32'hFFFF_FFFF, then read hi/lo across the wrap
//   - time_hi: mtime hi written (mtime and mtimecmp compared across the 32-bit halves)
//   - random: one fully random item (any register, any strobe, unmapped offsets)
// The current mtime comes from the monitor-side clocking block of the interface
// (set by the test), so the values chase the running counter.
// =============================================================================
package clint_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    class clint_seq extends base_seq #(clint_item);

        `uvm_object_utils(clint_seq)

        virtual clint_interface vif;

        function new (string name = "clint_seq");
            super.new(name);
            num_items = 3000;               // scenarios
        endfunction:new

        // One transfer of the given kind; data overrides PWData and the strobes become full
        task send (clint_kind_t k, bit use_data = 0, logic [31:0] data = '0);
            item = clint_item::type_id::create("item");
            start_item(item);
            if (!item.randomize() with {kind == k;})
                `uvm_error(get_type_name(), "Item randomization failed")
            if (use_data)
            begin
                item.PWData = data;
                item.PStrb = 4'hF;
            end
            finish_item(item);
        endtask:send

        task send_random ();
            item = clint_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error(get_type_name(), "Item randomization failed")
            finish_item(item);
        endtask:send_random

        task cmp_update ();
            logic [63:0] target;
            target = vif.pck.MTime + 64'($urandom_range(0, 40)) - 64'd4;
            send(K_CMP_HI_W, 1, 32'hFFFF_FFFF);
            send(K_CMP_LO_W, 1, target[31:0]);
            send(K_CMP_HI_W, 1, target[63:32]);
        endtask:cmp_update

        task time_wrap ();
            send(K_TIME_LO_W, 1, 32'hFFFF_FFFF - 32'($urandom_range(0, 5)));
            repeat(6)
            begin
                send(K_TIME_HI_R);
                send(K_TIME_LO_R);
            end
        endtask:time_wrap

        task time_hi ();
            send(K_TIME_HI_W, 1, ($urandom_range(0, 1) == 0) ? 32'h0000_0000 : 32'hFFFF_FFFF - 32'($urandom_range(0, 3)));
            send(K_TIME_HI_R);
        endtask:time_hi

        virtual task body ();
            int pick;
            repeat(num_items)
            begin
                pick = $urandom_range(0, 99);
                if (pick < 30)
                    cmp_update();
                else if (pick < 40)
                    time_wrap();
                else if (pick < 50)
                    time_hi();
                else
                    send_random();
            end
        endtask:body

    endclass:clint_seq

endpackage:clint_seq_pkg

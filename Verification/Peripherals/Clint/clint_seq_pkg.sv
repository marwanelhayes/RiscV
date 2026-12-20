// Used by clint_test_pkg.
package clint_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_test as the stimulus sequence.
    class clint_seq extends base_seq #(clint_item);

        `uvm_object_utils(clint_seq)

        virtual clint_interface vif;

        // Constructs the sequence and sets the item count.
        function new (string name = "clint_seq");
            super.new(name);
            num_items = 3000;
        endfunction:new

        // Sends one transfer of the given kind, where data overrides PWData and the strobes become full.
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

        // Sends one fully random transfer.
        task send_random ();
            item = clint_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error(get_type_name(), "Item randomization failed")
            finish_item(item);
        endtask:send_random

        // Writes mtimecmp to a value near the current time through staged high and low word writes.
        task cmp_update ();
            logic [63:0] target;
            target = vif.pck.MTime + 64'($urandom_range(0, 40)) - 64'd4;
            send(K_CMP_HI_W, 1, 32'hFFFF_FFFF);
            send(K_CMP_LO_W, 1, target[31:0]);
            send(K_CMP_HI_W, 1, target[63:32]);
        endtask:cmp_update

        // Writes mtime just below the low-word wrap and then reads both words repeatedly.
        task time_wrap ();
            send(K_TIME_LO_W, 1, 32'hFFFF_FFFF - 32'($urandom_range(0, 5)));
            repeat(6)
            begin
                send(K_TIME_HI_R);
                send(K_TIME_LO_R);
            end
        endtask:time_wrap

        // Writes the high word of mtime to a boundary value and reads it back.
        task time_hi ();
            send(K_TIME_HI_W, 1, ($urandom_range(0, 1) == 0) ? 32'h0000_0000 : 32'hFFFF_FFFF - 32'($urandom_range(0, 3)));
            send(K_TIME_HI_R);
        endtask:time_hi

        // Issue an explicit transfer with controlled byte lanes, stalls and reset.
        task beat(clint_kind_t k, bit split, logic [31:0] data = 0,
                  bit [3:0] mask = 4'hf, int gap = 0, bit reset_n = 1);
            item = clint_item::type_id::create("beat");
            start_item(item);
            if (!item.randomize() with {kind == k;})
                `uvm_fatal(get_type_name(), "Unable to construct CLINT beat")
            item.rst = reset_n;
            item.PSplit = split;
            item.PWData = data;
            item.PStrb = item.PWrite ? mask : 0;
            item.Gap = gap;
            finish_item(item);
        endtask

        // Cross a carry inside a read, then check mixed compare words and masked writes.
        task pairs();
            beat(K_TIME_HI_W, 0, 0);
            beat(K_TIME_LO_W, 0, 32'hffff_fffe);
            beat(K_TIME_LO_R, 1, 0, 0, 2*vif.ratio);
            beat(K_TIME_HI_R, 1);
            beat(K_TIME_HI_R, 0);
            beat(K_TIME_LO_W, 0, 32'h1000);
            beat(K_CMP_HI_W, 0, 1);
            beat(K_CMP_LO_W, 0, 32'hffff_ffff);
            beat(K_CMP_LO_W, 1, 0, 4'hf, vif.ratio);
            beat(K_CMP_HI_W, 1, 2);
            beat(K_CMP_LO_R, 1);
            beat(K_CMP_HI_R, 1);
            beat(K_TIME_LO_W, 0, 32'hfe);
            beat(K_TIME_LO_W, 1, 32'haa, 4'h1, 2*vif.ratio);
            beat(K_TIME_HI_W, 1, 32'h1234_5678, 4'h5);
            for (int mask=1; mask<=15; mask++)
            begin
                beat(K_TIME_LO_W, 1, $urandom, mask[3:0], mask%4);
                beat(K_TIME_HI_W, 1, $urandom, 4'(16-mask));
                beat(K_CMP_LO_W, 1, $urandom, mask[3:0]);
                beat(K_CMP_HI_W, 1, $urandom, 4'(16-mask));
                beat(K_CMP_LO_R, 1);
                beat(K_CMP_HI_R, 1);
                beat(K_TIME_LO_R, 1);
                beat(K_TIME_HI_R, 1);
            end
            beat(K_CMP_LO_W, 1, 32'h1234);
            beat(K_MSIP_R, 0, 0, 0, 1, 0);
            beat(K_CMP_HI_R, 0, 0, 0, 2);
        endtask

        // Count complete RTC periods while the timer free-runs, independently of the predictor.
        task rate(int unsigned period);
            logic [63:0] first;
            vif.ratio = period;
            beat(K_MSIP_R, 0, 0, 0, 2);
            repeat (2) @(posedge vif.rtc_i);
            @(vif.pck);
            first = vif.pck.MTime;
            repeat (8*period) @(vif.pck);
            if (vif.pck.MTime !== first + 64'd8)
                `uvm_error(get_type_name(), $sformatf("Incorrect mtime rate at ratio %0d", period))
            pairs();
        endtask

        // Preserve the original random scenarios for each of the three clock ratios.
        task scenarios();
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
        endtask:scenarios

        // Exercise the fast, odd and slow clock ratios in every seed.
        virtual task body ();
            rate(4);
            scenarios();
            rate(5);
            scenarios();
            rate(100);
            scenarios();
            `uvm_info(get_type_name(), "RTC RATIOS PASS 4 5 100", UVM_LOW)
        endtask:body

    endclass:clint_seq

endpackage:clint_seq_pkg

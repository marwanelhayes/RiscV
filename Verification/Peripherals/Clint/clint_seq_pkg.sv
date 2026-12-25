// Used by clint_test_pkg.
package clint_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import apb_item_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_env and the CLINT virtual sequences: one handle per active agent.
    class clint_vsequencer extends base_vsequencer;

        `uvm_component_utils(clint_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "clint_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(apb_item) apb_sqr;

    endclass:clint_vsequencer

    // Used by clint_test as the stimulus sequence.
    class clint_vseq extends base_vseq #(clint_vsequencer);

        `uvm_object_utils(clint_vseq)

        virtual clint_interface vif;
        clint_xfer   item;
        int unsigned ratio = 4;

        // Constructs the sequence and sets the item count.
        function new (string name = "clint_vseq");
            super.new(name);
            num_items = 3000;
        endfunction:new

        // Sends one transfer of the given kind, where data overrides PWData and the strobes become full.
        task send (clint_kind_t k, bit use_data = 0, logic [31:0] data = '0);
            item = clint_xfer::type_id::create("item");
            if (!item.randomize() with {kind == k;})
                `uvm_error(get_type_name(), "Item randomization failed")
            if (use_data)
            begin
                item.PWData = data;
                item.PStrb = 4'hF;
            end
            send_on(p_sequencer.apb_sqr, item);
        endtask:send

        // Sends one fully random transfer, sometimes with a short reset that starts in its setup phase.
        task send_random ();
            item = clint_xfer::type_id::create("item");
            if (!item.randomize())
                `uvm_error(get_type_name(), "Item randomization failed")
            if ($urandom_range(0, 500) == 0)
            fork
                reset();
                send_on(p_sequencer.apb_sqr, item);
            join
            else
                send_on(p_sequencer.apb_sqr, item);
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
            item = clint_xfer::type_id::create("item");
            if (!item.randomize() with {kind == k;})
                `uvm_fatal(get_type_name(), "Unable to construct CLINT beat")
            item.PAUser = split;
            item.PWData = data;
            item.PStrb = item.PWrite ? mask : 0;
            item.Gap = gap;
            fork
                if (!reset_n)
                    reset(2 + gap);
                send_on(p_sequencer.apb_sqr, item);
            join
        endtask:beat

        // Sets the number of clock cycles of one rtc_i period.
        task set_ratio (int unsigned r);
            ratio = r;
            idle(1, r);
        endtask:set_ratio

        // Cross a carry inside a read, then check mixed compare words and masked writes.
        task pairs();
            beat(K_TIME_HI_W, 0, 0);
            beat(K_TIME_LO_W, 0, 32'hffff_fffe);
            beat(K_TIME_LO_R, 1, 0, 0, 2*ratio);
            beat(K_TIME_HI_R, 1);
            beat(K_TIME_HI_R, 0);
            beat(K_TIME_LO_W, 0, 32'h1000);
            beat(K_CMP_HI_W, 0, 1);
            beat(K_CMP_LO_W, 0, 32'hffff_ffff);
            beat(K_CMP_LO_W, 1, 0, 4'hf, ratio);
            beat(K_CMP_HI_W, 1, 2);
            beat(K_CMP_LO_R, 1);
            beat(K_CMP_HI_R, 1);
            beat(K_TIME_LO_W, 0, 32'hfe);
            beat(K_TIME_LO_W, 1, 32'haa, 4'h1, 2*ratio);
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
            set_ratio(period);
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

    endclass:clint_vseq

    // Used by clint_test_pkg as the directed sequence run after the main sequence.
    class clint_directed_vseq extends clint_vseq;

        `uvm_object_utils(clint_directed_vseq)

        // Constructs the sequence.
        function new (string name = "clint_directed_vseq");
            super.new(name);
        endfunction:new

        // Releases reset once with rtc_i high and once with rtc_i low, then lets the next rising edge count.
        task rtc_reset ();
            set_ratio(100);
            beat(K_MSIP_R, 0, 0, 4'hF, 2);
            repeat (2) @(posedge vif.rtc_i);
            beat(K_MSIP_R, 0, 0, 4'hF, 4, 0);
            beat(K_TIME_LO_R, 0, 0, 4'hF, 8);
            @(negedge vif.rtc_i);
            beat(K_MSIP_R, 0, 0, 4'hF, 4, 0);
            beat(K_TIME_LO_R, 0, 0, 4'hF, 8);
            @(posedge vif.rtc_i);
            beat(K_TIME_LO_R, 0, 0, 4'hF, 8);
        endtask:rtc_reset

        // Writes mtime just below all ones and lets it count through the 64-bit wrap.
        task mtime_wrap ();
            beat(K_TIME_LO_W, 0, 0);
            beat(K_TIME_HI_W, 0, 32'hFFFF_FFFF);
            beat(K_TIME_LO_W, 0, 32'hFFFF_FFFE, 4'hF, 3 * ratio);
            beat(K_TIME_HI_R, 0);
            beat(K_TIME_LO_R, 0, 0, 4'hF, 2);
        endtask:mtime_wrap

        // Accesses every ordered pair of registers in consecutive access phases.
        task back_to_back ();
            clint_kind_t wr_kind [5] = '{K_MSIP_W, K_CMP_LO_W, K_CMP_HI_W, K_TIME_LO_W, K_TIME_HI_W};
            clint_kind_t rd_kind [5] = '{K_MSIP_R, K_CMP_LO_R, K_CMP_HI_R, K_TIME_LO_R, K_TIME_HI_R};
            for (int a = 0; a < 5; a++)
            begin
                for (int b = 0; b < 5; b++)
                begin
                    beat(wr_kind[a], 0, 32'(5*a + b));
                    beat(rd_kind[b], 0);
                end
            end
            beat(K_MSIP_R, 0, 0, 4'hF, 2);
        endtask:back_to_back

        // Carries mtime into its high word inside a split read, a split compare write and a split time write.
        task wide_atomic ();
            beat(K_TIME_HI_W, 0, 7);
            beat(K_TIME_LO_W, 0, 32'hFFFF_FFFE);
            beat(K_TIME_LO_R, 1, 0, 4'hF, 3 * ratio);
            beat(K_TIME_HI_R, 1);
            beat(K_TIME_HI_W, 0, 0);
            beat(K_TIME_LO_W, 0, 32'h100);
            beat(K_CMP_HI_W, 0, 0);
            beat(K_CMP_LO_W, 0, 32'hFFFF_FFF0);
            beat(K_CMP_LO_W, 1, 32'h10, 4'hF, 2 * ratio);
            beat(K_CMP_HI_W, 1, 1);
            beat(K_TIME_LO_W, 0, 32'hFFFF_FFFE);
            beat(K_TIME_LO_W, 1, 32'hFFFF_FFFF, 4'hF, 3 * ratio);
            beat(K_TIME_HI_W, 1, 5);
            beat(K_TIME_LO_R, 1);
            beat(K_TIME_HI_R, 1, 0, 4'hF, 2);
        endtask:wide_atomic

        // Reads high, low and high across a carry with the split sideband low after a split read.
        task narrow_live ();
            beat(K_TIME_HI_W, 0, 2);
            beat(K_TIME_LO_W, 0, 32'hFFFF_FFFC);
            beat(K_TIME_LO_R, 1);
            beat(K_TIME_HI_R, 1);
            beat(K_TIME_HI_R, 0);
            beat(K_TIME_LO_R, 0, 0, 4'hF, 4 * ratio);
            beat(K_TIME_HI_R, 0);
            beat(K_CMP_LO_W, 0, 0);
            beat(K_CMP_LO_R, 0, 0, 4'hF, 2);
        endtask:narrow_live

        // Writes each register with every strobe value and a different byte in each lane, from two known values, and reads it back.
        task byte_strobes ();
            clint_kind_t wr_kind [5] = '{K_MSIP_W, K_CMP_LO_W, K_CMP_HI_W, K_TIME_LO_W, K_TIME_HI_W};
            clint_kind_t rd_kind [5] = '{K_MSIP_R, K_CMP_LO_R, K_CMP_HI_R, K_TIME_LO_R, K_TIME_HI_R};
            foreach (wr_kind[r])
            begin
                for (int m = 0; m < 32; m++)
                begin
                    beat(wr_kind[r], 0, m[4] ? 32'h1010_1010 : 32'h0101_0101);
                    beat(wr_kind[r], 0, m[4] ? 32'h4433_2211 : 32'h8866_4422, m[3:0]);
                    beat(rd_kind[r], 0);
                end
            end
            beat(K_MSIP_W, 0, 0);
        endtask:byte_strobes

        // Runs the named directed groups, the reset group at the slow ratio and the rest at the fast one.
        virtual task body ();
            rtc_reset();
            `uvm_info("DIRECTED", "DIRECTED clint_rtc_reset", UVM_LOW)
            set_ratio(4);
            beat(K_MSIP_R, 0, 0, 4'hF, 2);
            repeat (2) @(posedge vif.rtc_i);
            mtime_wrap();
            `uvm_info("DIRECTED", "DIRECTED clint_mtime_wrap", UVM_LOW)
            back_to_back();
            `uvm_info("DIRECTED", "DIRECTED clint_back_to_back", UVM_LOW)
            wide_atomic();
            `uvm_info("DIRECTED", "DIRECTED clint_wide_atomic", UVM_LOW)
            narrow_live();
            `uvm_info("DIRECTED", "DIRECTED clint_narrow_live", UVM_LOW)
            byte_strobes();
            `uvm_info("DIRECTED", "DIRECTED clint_byte_strobes", UVM_LOW)
            idle(3);
        endtask:body

    endclass:clint_directed_vseq

endpackage:clint_seq_pkg

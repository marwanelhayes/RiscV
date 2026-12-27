// Used by ddr5_test_pkg.
package ddr5_vseq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import axi_item_pkg::*;
    import apb_item_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_mem_pkg::*;
    import ddr5_reg_pkg::*;
    import ddr5_vsequencer_pkg::*;

    localparam int LOG = $clog2(AXI_DB);
    localparam int BL = 32 / AXI_DB;
    localparam int B_FIXED = 0;
    localparam int B_INCR = 1;
    localparam int B_WRAP = 2;

    // Used by every ddr5 virtual sequence as the base class with the register, initialization and burst tasks.
    class ddr5_base_seq extends base_vseq #(ddr5_vsequencer);

        `uvm_object_utils(ddr5_base_seq)

        // Constructs the sequence.
        function new (string name = "ddr5_base_seq");
            super.new(name);
        endfunction:new

        axi_item open_q [$];
        bit      junk;

        // Makes a write show random data and strobes in the idle cycles of its data channel.
        function void add_junk (axi_item it);
            if (!junk || !it.write)
                return;
            it.w_junk = 1;
            it.w_delay = $urandom_range(0, 3);
            it.w_gap = $urandom_range(0, 2);
        endfunction:add_junk

        // Lets n steps of the time base pass, which runs while the clocks are stopped.
        task free_time (int unsigned n);
            repeat (n) @(ddr5_free_tick);
        endtask:free_time

        // Reports an output that is not at its reset level.
        function void check_reset_levels ();
            if (p_sequencer.axi_vif.MBValid !== 1'b0 || p_sequencer.axi_vif.MRRValid !== 1'b0)
                `uvm_error(get_type_name(), "BVALID or RVALID not low in reset with stopped clocks")
            if (p_sequencer.phy_vif.DfiResetN !== 1'b0 || p_sequencer.phy_vif.DfiCsN !== 4'h0)
                `uvm_error(get_type_name(), "RESET_n or CS_n not low in reset with stopped clocks")
        endfunction:check_reset_levels

        // Stops all clocks, asserts reset, checks the output levels and starts the clocks again before the release.
        task stopped_reset (int unsigned n = 40);
            wait_dfi($urandom_range(0, 5));
            p_sequencer.phy_vif.StopClocks = 1;
            free_time($urandom_range(3, 30));
            fork
                hard_reset(n);
                begin
                    free_time($urandom_range(20, 200));
                    check_reset_levels();
                    p_sequencer.phy_vif.StopClocks = 0;
                end
            join
        endtask:stopped_reset

        // Names the test, runs its scenario and lets the queued work end.
        virtual task body ();
            `uvm_info("DIRECTED", $sformatf("DIRECTED %s", get_type_name()), UVM_NONE)
            wait_dfi(20);
            scenario();
            drain();
            wait_dfi(1000);
        endtask:body

        // Holds the stimulus of one test.
        virtual task scenario ();
        endtask:scenario

        // Lets n controller clocks pass.
        task wait_dfi (int unsigned n);
            repeat (n) @(p_sequencer.phy_vif.pck);
        endtask:wait_dfi

        // Lets n AXI clocks pass.
        task clocks (int unsigned n);
            repeat (n) @(p_sequencer.axi_vif.pck);
        endtask:clocks

        // Runs one APB transfer and returns the read data.
        task apb_xfer (bit write, bit [11:0] addr, bit [31:0] data, bit [3:0] strb, int unsigned spacing, output bit [31:0] rdata);
            apb_item it;
            it = apb_item::type_id::create("it");
            it.PWrite = write;
            it.PAddr = 32'(addr);
            it.PWData = data;
            it.PStrb = write ? strb : 4'h0;
            it.Gap = spacing;
            send_on(p_sequencer.apb_sqr, it);
            rdata = it.PRData;
        endtask:apb_xfer

        // Writes one register.
        task reg_wr (bit [11:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF, int unsigned spacing = 0);
            bit [31:0] unused;
            apb_xfer(1'b1, addr, data, strb, spacing, unused);
        endtask:reg_wr

        // Reads one register.
        task reg_rd (bit [11:0] addr, output bit [31:0] data);
            apb_xfer(1'b0, addr, '0, 4'h0, 0, data);
        endtask:reg_rd

        // Reads one register for the checkers only.
        task reg_peek (bit [11:0] addr);
            bit [31:0] unused;
            reg_rd(addr, unused);
        endtask:reg_peek

        // Reads every register of the map.
        task read_all ();
            for (int i = 0; i < R_COUNT; i++)
            begin
                reg_peek(R_ALL[i]);
            end
        endtask:read_all

        // Reads the status register.
        task get_state (output bit rdy, output bit [3:0] code);
            bit [31:0] d;
            reg_rd(R_STATUS, d);
            rdy = d[0];
            code = d[7:4];
        endtask:get_state

        // Writes short initialization times and Start.
        task start_init (int unsigned t1 = 420, int unsigned t3 = 100);
            reg_wr(R_TINIT1, t1);
            reg_wr(R_TINIT3, t3);
            reg_wr(R_CTRL, 32'h1);
        endtask:start_init

        // Polls the status register until Ready, with a pause between the polls.
        task wait_ready (int unsigned pause = 20, int unsigned polls = 4000);
            bit rdy;
            bit [3:0] code;
            repeat (polls)
            begin
                get_state(rdy, code);
                if (rdy)
                    return;
                wait_dfi(pause);
            end
            `uvm_error(get_type_name(), $sformatf("Ready never set, state %0d", code))
        endtask:wait_ready

        // Initializes with short times and waits for Ready.
        task bring_up ();
            start_init();
            wait_ready();
        endtask:bring_up

        // Asserts reset between clock edges, forgets the open accesses and waits for the release.
        task hard_reset (int unsigned n = 20);
            reset(n, 1'b1, $urandom_range(0, 2));
            open_q.delete();
            p_sequencer.axi_vif.b_hold = 0;
            p_sequencer.axi_vif.r_hold = 0;
            wait_dfi(80);
        endtask:hard_reset

        // Builds one access; a write gets random data and every strobe of its lanes.
        function axi_item mk (bit write, bit [31:0] addr, int unsigned len = 0, int unsigned size = LOG, int unsigned burst = B_INCR);
            axi_item it;
            bit [30:0] base;
            int lo;
            int hi;
            bit [AXI_DB-1:0] s;
            it = axi_item::type_id::create("it");
            it.write = write;
            it.addr = AXI_AW'(addr);
            it.len = 8'(len);
            it.size = CACHE_AXI_SIZE'(size);
            it.burst = axi_burst_t'(2'(burst));
            it.rready_pct = 100;
            it.id = AXI_IDW'($urandom() % (32'd1 << ddr5_id_width));
            if (write)
            begin
                for (int n = 0; n <= len; n++)
                begin
                    s = '1;
                    if (size <= LOG)
                    begin
                        ddr5_mem::span(it, n, base, lo, hi);
                        s = '0;
                        for (int l = lo; l <= hi; l++)
                        begin
                            s[l] = 1'b1;
                        end
                    end
                    it.wdata.push_back(AXI_DW'({$urandom(), $urandom()}));
                    it.wstrb.push_back(s);
                end
            end
            add_junk(it);
            return it;
        endfunction:mk

        // Queues one access on the AXI agent without waiting for its end.
        task send (axi_item it);
            it.queued = 1;
            send_on(p_sequencer.axi_sqr, it);
            open_q.push_back(it);
        endtask:send

        // Queues one write.
        task wr (bit [31:0] addr, int unsigned len = BL - 1, int unsigned size = LOG, int unsigned burst = B_INCR);
            send(mk(1'b1, addr, len, size, burst));
        endtask:wr

        // Queues one read.
        task rd (bit [31:0] addr, int unsigned len = BL - 1, int unsigned size = LOG, int unsigned burst = B_INCR);
            send(mk(1'b0, addr, len, size, burst));
        endtask:rd

        // Waits for one access with a bound and reports an access that never ends.
        task wait_done (axi_item it);
            fork
                begin
                    fork
                        wait (it.done);
                        begin
                            clocks(40000);
                            `uvm_error(get_type_name(), $sformatf("access did not end: %s", it.convert2str()))
                        end
                    join_any
                    disable fork;
                end
            join
        endtask:wait_done

        // Waits for every queued access.
        task drain ();
            while (open_q.size() != 0)
            begin
                wait_done(open_q.pop_front());
            end
        endtask:drain

        // Writes a burst and reads it back with the same shape.
        task rw (bit [31:0] addr, int unsigned len = BL - 1, int unsigned size = LOG, int unsigned burst = B_INCR);
            wr(addr, len, size, burst);
            drain();
            rd(addr, len, size, burst);
            drain();
        endtask:rw

        // Writes every 32-byte block of a range.
        task fill (bit [31:0] addr, int unsigned bytes);
            for (int unsigned o = 0; o < bytes; o += 32)
            begin
                wr(addr + o);
            end
            drain();
        endtask:fill

        // Reads every 32-byte block of a range.
        task read_back (bit [31:0] addr, int unsigned bytes);
            for (int unsigned o = 0; o < bytes; o += 32)
            begin
                rd(addr + o);
            end
            drain();
        endtask:read_back

        // Sets the strobes of a 32-byte aligned INCR write from one mask of the block.
        function void set_strobes (axi_item it, bit [31:0] m);
            foreach (it.wstrb[n])
            begin
                it.wstrb[n] = AXI_DB'(m >> ((n % BL) * AXI_DB));
            end
        endfunction:set_strobes

        // Waits for BVALID, or for RVALID, and reports one that never rises.
        task wait_valid (bit write);
            repeat (4000)
            begin
                @(p_sequencer.axi_vif.pck);
                if ((write ? p_sequencer.axi_vif.pck.MBValid : p_sequencer.axi_vif.pck.MRRValid) === 1'b1)
                    return;
            end
            `uvm_error(get_type_name(), write ? "BVALID never rose with BREADY low" : "RVALID never rose with RREADY low")
        endtask:wait_valid

        // Waits until n more REFab commands were seen.
        task wait_ref (int unsigned n);
            int unsigned target;
            target = ddr5_ref_count + n;
            repeat (n * 4000)
            begin
                if (ddr5_ref_count >= target)
                    return;
                wait_dfi(1);
            end
            `uvm_error(get_type_name(), "expected REFab commands did not come")
        endtask:wait_ref

        // Queues interleaved writes and reads of one bank with changing rows and columns.
        task same_bank (bit [31:0] base, int unsigned n);
            for (int unsigned k = 0; k < n; k++)
            begin
                wr(base + (k % 4) * 32'h8000 + (k % 8) * 32'h80);
                rd(base + ((k + 1) % 4) * 32'h8000 + (k % 8) * 32'h80);
            end
        endtask:same_bank

        // Queues write, read and partial write pairs for one relation between two addresses.
        task pairs (bit [31:0] a, bit [31:0] rel, int unsigned n);
            axi_item it;
            for (int unsigned k = 0; k < n; k++)
            begin
                wr(a);
                rd(a + rel);
            end
            drain();
            for (int unsigned k = 0; k < n; k++)
            begin
                wr(a);
                it = mk(1'b1, a + rel, BL - 1);
                set_strobes(it, $urandom() | 32'h1);
                if (k[0])
                    set_strobes(it, '1);
                send(it);
            end
            drain();
            for (int unsigned k = 0; k < n; k++)
            begin
                rd(a, 2 * BL - 1);
                rd(a + rel);
            end
            drain();
        endtask:pairs

        // Builds one random legal burst inside a region, with random strobes.
        function axi_item rand_item (bit [31:0] lo_addr, int unsigned region);
            axi_item it;
            it = axi_item::type_id::create("it");
            it.legal_limits = 1;
            if (!it.randomize() with { addr inside {[lo_addr : lo_addr + region - 1]};
                                       burst dist {INCR := 6, FIXED := 2, WRAP := 2};
                                       len dist {0 := 3, [1:3] :/ 3, [4:15] :/ 3, [16:63] :/ 1, [64:255] :/ 1}; })
                `uvm_error(get_type_name(), "burst randomization failed")
            it.id = AXI_IDW'($urandom() % (32'd1 << ddr5_id_width));
            if (it.write)
            begin
                axi_item full;
                full = mk(1'b1, 32'(it.addr), it.len, it.size, int'(it.burst));
                it.wstrb = full.wstrb;
                foreach (it.wstrb[n])
                begin
                    if ($urandom_range(0, 1) == 1)
                        it.wstrb[n] = it.wstrb[n] & AXI_DB'($urandom());
                end
            end
            return it;
        endfunction:rand_item

        // Queues n random bursts and drains them now and then; stalls adds READY and VALID delays.
        task random_traffic (bit [31:0] base, int unsigned region, int unsigned n, bit stalls = 0);
            axi_item it;
            for (int unsigned k = 0; k < n; k++)
            begin
                it = rand_item(base, region);
                if (!stalls)
                begin
                    it.aw_delay = 0;
                    it.w_delay = 0;
                    it.w_gap = 0;
                    it.b_delay = 0;
                    it.rready_pct = 100;
                    add_junk(it);
                end
                else
                begin
                    it.ready_after_valid = ($urandom_range(0, 3) == 0);
                    it.r_stall = ($urandom_range(0, 3) == 0) ? $urandom_range(1, 200) : 0;
                    it.r_stall_beat = $urandom_range(0, it.len);
                    if ($urandom_range(0, 3) == 0)
                        it.w_gap = $urandom_range(3, 20);
                end
                send(it);
                if ($urandom_range(0, 9) == 0)
                    drain();
            end
            drain();
        endtask:random_traffic

    endclass:ddr5_base_seq

    // Used by ddr5_test_pkg.
    class axi_basic_rw_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_basic_rw_vseq)

        // Constructs the sequence.
        function new (string name = "axi_basic_rw_vseq");
            super.new(name);
        endfunction:new

        // Single and short bursts at the lowest, a middle and the highest address, with idle time between.
        virtual task scenario ();
            bit [31:0] at [3];
            at = '{32'h0, 32'h2AAA_AAA0, 32'h7FFF_FF00};
            bring_up();
            p_sequencer.phy_vif.GlitchAxi = 1;
            foreach (at[i])
            begin
                rw(at[i], 0);
                rw(at[i] + 32'h40, BL - 1);
                rw(at[i] + 32'h80, 3);
                clocks(50);
            end
            for (int b = 4; b < 31; b++)
            begin
                wr(32'h1 << b);
            end
            drain();
            for (int b = 4; b < 31; b++)
            begin
                rd(32'h1 << b);
            end
        endtask:scenario

    endclass:axi_basic_rw_vseq

    // Used by ddr5_test_pkg.
    class axi_reset_each_state_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_reset_each_state_vseq)

        // Constructs the sequence.
        function new (string name = "axi_reset_each_state_vseq");
            super.new(name);
        endfunction:new

        // Resets with each channel idle, in progress and stalled, then uses the port again.
        virtual task scenario ();
            axi_item it;
            for (int k = 0; k < 14; k++)
            begin
                bring_up();
                rw(32'h1000);
                // Selects the channel state at the reset.
                case (k % 7)
                    0: clocks(10);
                    1:
                    begin
                        wr(32'h2000, 4 * BL - 1);
                        clocks(1);
                    end
                    2:
                    begin
                        it = mk(1'b1, 32'h2000, 4 * BL - 1);
                        it.w_gap = 2;
                        send(it);
                        clocks(12);
                    end
                    3:
                    begin
                        p_sequencer.axi_vif.b_hold = 1;
                        wr(32'h2000);
                        wait_valid(1'b1);
                        clocks(k);
                    end
                    4:
                    begin
                        rd(32'h1000);
                        clocks(1);
                    end
                    5:
                    begin
                        p_sequencer.axi_vif.r_hold = 1;
                        rd(32'h1000);
                        wait_valid(1'b0);
                        clocks(k);
                    end
                    default:
                    begin
                        rd(32'h1000, 4 * BL - 1);
                        wait_valid(1'b0);
                        clocks(2);
                    end
                endcase
                if (k >= 7)
                    stopped_reset();
                else
                    hard_reset();
            end
            bring_up();
            rw(32'h1000);
        endtask:scenario

    endclass:axi_reset_each_state_vseq

    // Used by ddr5_test_pkg.
    class axi_handshake_hold_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_handshake_hold_vseq)

        // Constructs the sequence.
        function new (string name = "axi_handshake_hold_vseq");
            super.new(name);
        endfunction:new

        // VALID and READY in every order, late READY, READY held low until VALID and stalls inside bursts.
        virtual task scenario ();
            axi_item it;
            int unsigned delays [4];
            int unsigned beats [3];
            delays = '{0, 1, 2, 10};
            beats = '{0, 2 * BL, 4 * BL - 1};
            bring_up();
            fill(32'h0, 256);
            p_sequencer.phy_vif.GlitchAxi = 1;
            clocks(50);
            for (int k = 0; k < 3; k++)
            begin
                foreach (delays[i])
                begin
                    it = mk(1'b1, 32'h0, BL - 1);
                    it.ready_after_valid = (k == 0);
                    it.bready_early = (k == 1);
                    it.b_delay = delays[i];
                    it.w_gap = i % 2;
                    send(it);
                    drain();
                    it = mk(1'b0, 32'h0, BL - 1);
                    it.ready_after_valid = (k == 0);
                    send(it);
                    drain();
                end
            end
            repeat (4)
            begin
                p_sequencer.axi_vif.b_hold = 1;
                wr(32'h20);
                wait_valid(1'b1);
                clocks(20);
                p_sequencer.axi_vif.b_hold = 0;
                drain();
                p_sequencer.axi_vif.r_hold = 1;
                rd(32'h20);
                wait_valid(1'b0);
                clocks(20);
                p_sequencer.axi_vif.r_hold = 0;
                drain();
            end
            foreach (beats[i])
            begin
                it = mk(1'b0, 32'h0, 4 * BL - 1);
                it.r_stall = 12;
                it.r_stall_beat = beats[i];
                send(it);
                drain();
            end
            wr(32'h40, 255);
            rd(32'h40, 255);
            drain();
            for (int k = 0; k < 120; k++)
            begin
                rd(32'h0);
                it = mk(1'b0, 32'h0, BL - 1);
                it.aw_delay = k;
                send(it);
                drain();
            end
        endtask:scenario

    endclass:axi_handshake_hold_vseq

    // Used by ddr5_test_pkg.
    class axi_ready_levels_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_ready_levels_vseq)

        // Constructs the sequence.
        function new (string name = "axi_ready_levels_vseq");
            super.new(name);
        endfunction:new

        // Checks that idle address channels are ready and the write data channel is not.
        task check_idle ();
            clocks(30);
            repeat (20)
            begin
                clocks(1);
                if (p_sequencer.axi_vif.pck.MAWReady !== 1'b1)
                    `uvm_error(get_type_name(), "AWREADY low with no write in progress")
                if (p_sequencer.axi_vif.pck.MARReady !== 1'b1)
                    `uvm_error(get_type_name(), "ARREADY low with no read in progress")
                if (p_sequencer.axi_vif.pck.MWReady !== 1'b0)
                    `uvm_error(get_type_name(), "WREADY high before a write address")
            end
        endtask:check_idle

        // Offers write data long before its address and checks that WREADY stays low until the address.
        task data_first ();
            axi_item it;
            bit seen;
            it = mk(1'b1, 32'h100, BL - 1);
            it.aw_delay = 30;
            seen = 0;
            send(it);
            repeat (25)
            begin
                clocks(1);
                if (p_sequencer.axi_vif.pck.MAWValid === 1'b1)
                    seen = 1;
                if (!seen && p_sequencer.axi_vif.pck.MWReady !== 1'b0)
                    `uvm_error(get_type_name(), "WREADY high before the write address")
            end
            drain();
        endtask:data_first

        // Idle levels before and after Ready, and write data before, with and after its address.
        virtual task scenario ();
            axi_item it;
            check_idle();
            data_first();
            check_idle();
            bring_up();
            check_idle();
            data_first();
            check_idle();
            rw(32'h100);
            it = mk(1'b1, 32'h100, BL - 1);
            it.w_delay = 10;
            send(it);
            drain();
            check_idle();
        endtask:scenario

    endclass:axi_ready_levels_vseq

    // Used by ddr5_test_pkg.
    class axi_write_order_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_write_order_vseq)

        // Constructs the sequence.
        function new (string name = "axi_write_order_vseq");
            super.new(name);
        endfunction:new

        // Write data before, with and after its address, with late last beats and reads beside them.
        virtual task scenario ();
            axi_item it;
            int unsigned lens [4];
            lens = '{0, 1, BL - 1, 4 * BL - 1};
            bring_up();
            fill(32'h1000, 128);
            foreach (lens[i])
            begin
                for (int k = 0; k < 3; k++)
                begin
                    it = mk(1'b1, 32'h0, lens[i]);
                    it.aw_delay = (k == 0) ? 12 : 0;
                    it.w_delay = (k == 2) ? 12 : 0;
                    it.w_gap = (i[0]) ? 10 : 0;
                    send(it);
                    rd(32'h1000);
                    drain();
                    rd(32'h0, lens[i]);
                    drain();
                end
            end
        endtask:scenario

    endclass:axi_write_order_vseq

    // Used by ddr5_test_pkg.
    class axi_incr_lengths_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_incr_lengths_vseq)

        // Constructs the sequence.
        function new (string name = "axi_incr_lengths_vseq");
            super.new(name);
        endfunction:new

        // INCR bursts of 1 to 256 beats at every size.
        virtual task scenario ();
            int unsigned lens [7];
            lens = '{0, 1, 14, 15, 16, 254, 255};
            bring_up();
            for (int s = 0; s <= LOG; s++)
            begin
                foreach (lens[i])
                begin
                    rw(32'h10000 + (s * 7 + i) * 32'h1000, lens[i], s);
                end
            end
        endtask:scenario

    endclass:axi_incr_lengths_vseq

    // Used by ddr5_test_pkg.
    class axi_fixed_lanes_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_fixed_lanes_vseq)

        // Constructs the sequence.
        function new (string name = "axi_fixed_lanes_vseq");
            super.new(name);
        endfunction:new

        // FIXED bursts, aligned and unaligned, with strobes that differ for each beat.
        virtual task scenario ();
            axi_item it;
            int unsigned lens [4];
            bit [31:0] a;
            bit [31:0] start;
            lens = '{0, 1, 14, 15};
            bring_up();
            a = 32'h2000_0000;
            for (int s = 0; s <= LOG; s++)
            begin
                foreach (lens[i])
                begin
                    for (int k = 0; k < 3; k++)
                    begin
                        start = a + ((k == 0) ? 0 : (k == 1) ? 1 : AXI_DB - 1);
                        fill(a, 64);
                        it = mk(1'b1, start, lens[i], s, B_FIXED);
                        foreach (it.wstrb[n])
                        begin
                            if (n != 0)
                                it.wstrb[n] = it.wstrb[n] & AXI_DB'($urandom());
                        end
                        send(it);
                        drain();
                        rd(start, lens[i], s, B_FIXED);
                        read_back(a, 64);
                        a += 32'h100;
                    end
                end
            end
        endtask:scenario

    endclass:axi_fixed_lanes_vseq

    // Used by ddr5_test_pkg.
    class axi_wrap_offsets_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_wrap_offsets_vseq)

        // Constructs the sequence.
        function new (string name = "axi_wrap_offsets_vseq");
            super.new(name);
        endfunction:new

        // WRAP bursts of every length and size from every transfer offset of the container.
        virtual task scenario ();
            int unsigned len;
            bring_up();
            for (int s = 0; s <= LOG; s++)
            begin
                for (int k = 1; k <= 4; k++)
                begin
                    len = (1 << k) - 1;
                    fill(32'h1000, 256);
                    for (int unsigned o = 0; o <= len; o++)
                    begin
                        wr(32'h1080 + (o << s), len, s, B_WRAP);
                        drain();
                        rd(32'h1080 + (o << s), len, s, B_WRAP);
                        read_back(32'h1000, 256);
                    end
                end
            end
        endtask:scenario

    endclass:axi_wrap_offsets_vseq

    // Used by ddr5_test_pkg.
    class axi_boundary_4k_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_boundary_4k_vseq)

        // Constructs the sequence.
        function new (string name = "axi_boundary_4k_vseq");
            super.new(name);
        endfunction:new

        // The longest bursts that end at offset 0xFFF or start at 0x000, with the neighbour bytes read back.
        virtual task scenario ();
            bit [31:0] pages [4];
            bit [31:0] p;
            int unsigned bytes;
            pages = '{32'h0, 32'h0001_1000, 32'h4000_3000, 32'h7FFF_E000};
            bring_up();
            foreach (pages[i])
            begin
                p = pages[i];
                for (int s = 0; s <= LOG; s++)
                begin
                    bytes = (s >= 4) ? 4096 : (256 << s);
                    fill(p + 32'h1000, 64);
                    fill(p + 32'h1000 - bytes - 32, 32);
                    rw(p + 32'h1000 - bytes, (bytes >> s) - 1, s);
                    read_back(p + 32'h1000, 64);
                    read_back(p + 32'h1000 - bytes - 32, 32);
                    rw(p, (bytes >> s) - 1, s);
                end
                rw(p + 32'h700, 255, LOG);
                rw(p + 32'h1000 - AXI_DB, 15, LOG, B_FIXED);
                rw(p + 32'h1000 - AXI_DB, 15, LOG, B_WRAP);
                rw(p + 32'hFFF, 0, 0);
                read_back(p + 32'h1000, 64);
            end
        endtask:scenario

    endclass:axi_boundary_4k_vseq

    // Used by ddr5_test_pkg.
    class axi_strobe_patterns_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_strobe_patterns_vseq)

        // Constructs the sequence.
        function new (string name = "axi_strobe_patterns_vseq");
            super.new(name);
        endfunction:new

        // Writes one block with a strobe mask and reads it back.
        task masked (bit [31:0] a, bit [31:0] m);
            axi_item it;
            it = mk(1'b1, a, BL - 1);
            set_strobes(it, m);
            send(it);
            drain();
            rd(a);
            drain();
        endtask:masked

        // One strobe, all, none and alternating strobes, and strobes low from the first, a middle and the last beat.
        virtual task scenario ();
            axi_item it;
            int unsigned from [3];
            from = '{0, 2 * BL, 4 * BL - 1};
            bring_up();
            junk = 1;
            fill(32'h0, 128);
            for (int i = 0; i < 32; i++)
            begin
                masked(32'h0, 32'h1 << i);
            end
            masked(32'h20, 32'hFFFF_FFFF);
            masked(32'h20, 32'h0);
            masked(32'h20, 32'h5555_5555);
            masked(32'h20, 32'hAAAA_AAAA);
            foreach (from[i])
            begin
                it = mk(1'b1, 32'h0, 4 * BL - 1);
                foreach (it.wstrb[n])
                begin
                    if (n >= from[i])
                        it.wstrb[n] = '0;
                end
                send(it);
                drain();
                read_back(32'h0, 128);
            end
            for (int s = 0; s < LOG; s++)
            begin
                it = mk(1'b1, 32'h40, 7, s);
                foreach (it.wdata[n])
                begin
                    for (int l = 0; l < AXI_DB; l++)
                    begin
                        if (!it.wstrb[n][l])
                            it.wdata[n][8*l +: 8] = 8'h00;
                    end
                end
                send(it);
                drain();
                read_back(32'h40, 32);
                it = mk(1'b1, 32'h40, 7, s);
                foreach (it.wstrb[n])
                begin
                    it.wstrb[n] = it.wstrb[n] & AXI_DB'($urandom());
                end
                send(it);
                drain();
                read_back(32'h40, 32);
            end
            it = mk(1'b1, 32'h41, 3);
            foreach (it.wdata[n])
            begin
                for (int l = 0; l < AXI_DB; l++)
                begin
                    if (!it.wstrb[n][l])
                        it.wdata[n][8*l +: 8] = 8'h00;
                end
            end
            send(it);
            drain();
            read_back(32'h40, 64);
        endtask:scenario

    endclass:axi_strobe_patterns_vseq

    // Used by ddr5_test_pkg.
    class axi_narrow_unaligned_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_narrow_unaligned_vseq)

        // Constructs the sequence.
        function new (string name = "axi_narrow_unaligned_vseq");
            super.new(name);
        endfunction:new

        // Every size at every start lane, read with every size, and unaligned against aligned with strobes.
        virtual task scenario ();
            axi_item it;
            bit [31:0] a;
            int unsigned n;
            bring_up();
            for (int s = 0; s <= LOG; s++)
            begin
                n = 1 << s;
                for (int unsigned o = 0; o < AXI_DB; o++)
                begin
                    a = 32'h3000 + o;
                    fill(32'h3000, 64);
                    wr(a, 3, s);
                    drain();
                    for (int r = 0; r <= LOG; r++)
                    begin
                        rd(a, 3, r);
                    end
                    read_back(32'h3000, 64);
                    it = mk(1'b1, a - (o % n), 3, s);
                    for (int unsigned l = 0; l < o % n; l++)
                    begin
                        it.wstrb[0][o - (o % n) + l] = 1'b0;
                    end
                    send(it);
                    drain();
                    rd(a, 3, s);
                    drain();
                    wr(a, 3, s, B_FIXED);
                    drain();
                    rd(a, 3, s, B_FIXED);
                    if (o % n == 0)
                    begin
                        wr(a, 3, s, B_WRAP);
                        drain();
                        rd(a, 3, s, B_WRAP);
                    end
                    read_back(32'h3000, 64);
                end
            end
        endtask:scenario

    endclass:axi_narrow_unaligned_vseq

    // Used by ddr5_test_pkg.
    class axi_legal_combo_sweep_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_legal_combo_sweep_vseq)

        // Constructs the sequence.
        function new (string name = "axi_legal_combo_sweep_vseq");
            super.new(name);
        endfunction:new

        // Every burst type with every size and its legal lengths.
        virtual task scenario ();
            int unsigned lens [4];
            bit [31:0] a;
            lens = '{31, 127, 254, 255};
            bring_up();
            a = 32'h5000_0000;
            for (int s = 0; s <= LOG; s++)
            begin
                for (int l = 0; l <= 16; l++)
                begin
                    rw(a + (s != 0), l, s, B_INCR);
                    a += 32'h1000;
                end
                foreach (lens[i])
                begin
                    rw(a, lens[i], s, B_INCR);
                    a += 32'h1000;
                end
                for (int l = 0; l <= 15; l++)
                begin
                    rw(a, l, s, B_FIXED);
                    a += 32'h1000;
                end
                for (int k = 1; k <= 4; k++)
                begin
                    rw(a + (32'd1 << s), (1 << k) - 1, s, B_WRAP);
                    a += 32'h1000;
                end
                for (int b = B_FIXED; b <= B_WRAP; b++)
                begin
                    rw(a + (32'd1 << s), 3, s, b);
                end
                a += 32'h1000;
            end
        endtask:scenario

    endclass:axi_legal_combo_sweep_vseq

    // Used by ddr5_test_pkg.
    class axi_id_return_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_id_return_vseq)

        // Constructs the sequence.
        function new (string name = "axi_id_return_vseq");
            super.new(name);
        endfunction:new

        // A write and a read in progress with ID zero, all ones and each bit alone.
        virtual task scenario ();
            axi_item it;
            bit [AXI_IDW-1:0] mask;
            bit [AXI_IDW-1:0] ids [$];
            mask = AXI_IDW'((32'd1 << ddr5_id_width) - 1);
            ids.push_back('0);
            ids.push_back(mask);
            for (int b = 0; b < ddr5_id_width; b++)
            begin
                ids.push_back(AXI_IDW'(1 << b));
            end
            bring_up();
            fill(32'h100, 128);
            foreach (ids[i])
            begin
                it = mk(1'b1, 32'h0, 4 * BL - 1);
                it.id = ids[i];
                send(it);
                it = mk(1'b0, 32'h100, 4 * BL - 1);
                it.id = ids[i] ^ mask;
                send(it);
                drain();
                it = mk(1'b0, 32'h0, 0);
                it.id = ids[i];
                send(it);
                drain();
            end
        endtask:scenario

    endclass:axi_id_return_vseq

    // Used by ddr5_test_pkg.
    class axi_refused_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_refused_vseq)

        // Constructs the sequence.
        function new (string name = "axi_refused_vseq");
            super.new(name);
        endfunction:new

        // One write and one read of each length.
        task lengths ();
            int unsigned lens [4];
            lens = '{0, 1, 15, 255};
            foreach (lens[i])
            begin
                wr(32'h800, lens[i]);
                rd(32'h800, lens[i]);
                drain();
            end
        endtask:lengths

        // Burst type 3 and each size above the data width.
        task illegal_forms ();
            wr(32'h800, 3, LOG, 3);
            rd(32'h800, 15, LOG, 3);
            drain();
            for (int s = 0; s < 8; s++)
            begin
                wr(32'h800, 1, s, 3);
                rd(32'h800, 1, s, 3);
                drain();
            end
            for (int s = LOG + 1; s < 8; s++)
            begin
                wr(32'h800, 1, s);
                rd(32'h800, 1, s);
                drain();
            end
        endtask:illegal_forms

        // Initializes with long command times and, between polls without pause, sends a legal and an illegal access.
        task init_sweep (int unsigned tmrw, int unsigned tmrd, int unsigned tdllk);
            bit rdy;
            bit [3:0] code;
            int unsigned s;
            int unsigned burst;
            hard_reset();
            p_sequencer.phy_vif.TrainDelay[0] = 1;
            p_sequencer.phy_vif.TrainDelay[1] = 1;
            reg_wr(R_TMRW, tmrw);
            reg_wr(R_TMRD, tmrd);
            reg_wr(R_TDLLK, tdllk);
            reg_wr(R_TRFC1, 511);
            start_init();
            for (int unsigned n = 0; n < 4000; n++)
            begin
                get_state(rdy, code);
                if (rdy)
                    break;
                wr(32'h800, 0, n % (LOG + 1));
                rd(32'h800, 0, n % (LOG + 1));
                burst = n[0] ? 3 : B_INCR;
                s = n[0] ? (n / 2) % 8 : LOG + 1 + (n / 2) % (7 - LOG);
                wr(32'h800, 0, s, burst);
                rd(32'h800, 0, s, burst);
                drain();
            end
            wait_ready();
        endtask:init_sweep

        // Refused transactions before Start, in the initialization, across Ready and by their form, then legal ones.
        virtual task scenario ();
            axi_item it;
            bit rdy;
            bit [3:0] code;
            bit [3:0] last;
            bit long_sent;
            illegal_forms();
            lengths();
            p_sequencer.phy_vif.TrainDelay[0] = 600;
            p_sequencer.phy_vif.TrainDelay[1] = 600;
            start_init();
            last = 0;
            long_sent = 0;
            repeat (4000)
            begin
                get_state(rdy, code);
                if (rdy || code >= 10)
                    break;
                if (code != last)
                begin
                    last = code;
                    if (code >= 6 && !long_sent)
                    begin
                        long_sent = 1;
                        p_sequencer.axi_vif.r_hold = 1;
                        rd(32'h800, 255);
                        it = mk(1'b1, 32'h800, 255);
                        it.w_gap = 40;
                        send(it);
                    end
                    else if (!long_sent)
                    begin
                        wr(32'h800);
                        rd(32'h800);
                        drain();
                    end
                end
                wait_dfi(10);
            end
            if (!long_sent)
                `uvm_error(get_type_name(), "the training states were not seen")
            wait_ready();
            p_sequencer.axi_vif.r_hold = 0;
            drain();
            fill(32'h800, 64);
            illegal_forms();
            read_back(32'h800, 64);
            rw(32'h800);
            init_sweep(2, 7, 511);
            init_sweep(31, 31, 511);
        endtask:scenario

    endclass:axi_refused_vseq

    // Used by ddr5_test_pkg.
    class axi_same_address_order_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_same_address_order_vseq)

        // Constructs the sequence.
        function new (string name = "axi_same_address_order_vseq");
            super.new(name);
        endfunction:new

        // Write and read pairs of one address: overlapped at each distance, after the response and while BVALID waits.
        virtual task scenario ();
            axi_item w;
            axi_item r;
            bring_up();
            fill(32'h0, 128);
            for (int k = 0; k < 24; k++)
            begin
                w = mk(1'b1, 32'h0, BL - 1);
                r = mk(1'b0, 32'h0, BL - 1);
                r.aw_delay = k;
                if (k[0])
                    r.id = w.id;
                send(w);
                send(r);
                drain();
                rd(32'h0);
                wr(32'h0);
                drain();
                wr(32'h0);
                wr(32'h0);
                drain();
                rd(32'h0);
                drain();
            end
            for (int k = 0; k < 24; k++)
            begin
                p_sequencer.axi_vif.b_hold = 1;
                w = mk(1'b1, 32'h20, (k % 3 == 0) ? 4 * BL - 1 : BL - 1);
                if (k[0])
                    set_strobes(w, $urandom() | 32'h1);
                send(w);
                wait_valid(1'b1);
                r = mk(1'b0, 32'h20, (k % 3 == 0) ? 4 * BL - 1 : BL - 1);
                r.aw_delay = k % 4;
                if (k[1])
                    r.id = w.id;
                send(r);
                wait_done(r);
                p_sequencer.axi_vif.b_hold = 0;
                drain();
            end
            for (int k = 0; k < 64; k++)
            begin
                p_sequencer.axi_vif.b_hold = 1;
                w = mk(1'b1, 32'h20, BL - 1);
                if (k[0])
                    set_strobes(w, $urandom() | 32'h1);
                r = mk(1'b0, 32'h20, BL - 1);
                r.aw_delay = k / 2;
                send(w);
                send(r);
                wait_done(r);
                p_sequencer.axi_vif.b_hold = 0;
                drain();
            end
            for (int k = 0; k < 120; k++)
            begin
                r = mk(1'b0, 32'h0, BL - 1);
                w = mk(1'b1, 32'h0, BL - 1);
                w.id = r.id;
                w.aw_delay = k;
                send(r);
                send(w);
                drain();
            end
        endtask:scenario

    endclass:axi_same_address_order_vseq

    // Used by ddr5_test_pkg.
    class axi_long_stall_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_long_stall_vseq)

        // Constructs the sequence.
        function new (string name = "axi_long_stall_vseq");
            super.new(name);
        endfunction:new

        // Long stalls of the response channels with full queues; no access may answer with an error.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 2048);
            repeat (3)
            begin
                p_sequencer.axi_vif.r_hold = 1;
                p_sequencer.axi_vif.b_hold = 1;
                for (int k = 0; k < 6; k++)
                begin
                    wr(32'h1000 + k * 32'h800, 255);
                    rd(32'h0, 255);
                end
                wait_dfi(3000);
                p_sequencer.axi_vif.b_hold = 0;
                wait_dfi(3000);
                p_sequencer.axi_vif.r_hold = 0;
                drain();
            end
        endtask:scenario

    endclass:axi_long_stall_vseq

    // Used by ddr5_test_pkg.
    class apb_timing_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_timing_vseq)

        // Constructs the sequence.
        function new (string name = "apb_timing_vseq");
            super.new(name);
        endfunction:new

        // Transfers from idle and without idle cycles, then Start, which must not answer with an error.
        virtual task scenario ();
            int unsigned spacing [4];
            spacing = '{0, 1, 2, 8};
            reg_wr(R_TRC, 33);
            p_sequencer.phy_vif.ApbOther = 1;
            wait_dfi(500);
            read_all();
            p_sequencer.phy_vif.ApbOther = 0;
            read_all();
            for (int i = 0; i < 8; i++)
            begin
                reg_wr(R_TRC, 20 + i, 4'hF, spacing[i % 4]);
                reg_peek(R_TRC);
                reg_wr(R_TRCD, 7 + i, 4'hF, spacing[(i + 1) % 4]);
                reg_wr(R_TRDA, 10 + i);
                reg_peek(R_TRCD);
                reg_peek(R_TRDA);
            end
            bring_up();
            p_sequencer.phy_vif.ApbOther = 1;
            wait_dfi(500);
            read_all();
            p_sequencer.phy_vif.ApbOther = 0;
            read_all();
            rw(32'h0);
        endtask:scenario

    endclass:apb_timing_vseq

    // Used by ddr5_test_pkg.
    class apb_reset_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_reset_vseq)

        // Constructs the sequence.
        function new (string name = "apb_reset_vseq");
            super.new(name);
        endfunction:new

        // Reset in the idle, setup and access states after registers left their reset values.
        virtual task scenario ();
            p_sequencer.phy_vif.GlitchApb = 1;
            for (int k = 0; k < 18; k++)
            begin
                for (int i = 2; i < R_COUNT; i++)
                begin
                    reg_wr(R_ALL[i], R_RESET[i] + 1);
                end
                if (k % 3 == 0)
                    hard_reset(40);
                else
                begin
                    fork
                        reg_wr(R_TMRD, 20);
                        begin
                            wait_dfi(k);
                            hard_reset(40);
                        end
                    join
                end
                read_all();
            end
        endtask:scenario

    endclass:apb_reset_vseq

    // Used by ddr5_test_pkg.
    class apb_register_map_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_register_map_vseq)

        // Constructs the sequence.
        function new (string name = "apb_register_map_vseq");
            super.new(name);
        endfunction:new

        // Reset values, all ones, all zeros, each field bit and each address bit alone, and the reset values again.
        virtual task scenario ();
            bit [31:0] v;
            read_all();
            for (int i = 1; i < R_COUNT; i++)
            begin
                reg_wr(R_ALL[i], 32'hFFFF_FFFF);
                reg_peek(R_ALL[i]);
                reg_wr(R_ALL[i], 32'h0);
                reg_peek(R_ALL[i]);
            end
            reg_wr(R_CTRL, 32'hFFFF_FFFE);
            reg_peek(R_CTRL);
            reg_wr(R_CTRL, 32'h0);
            reg_wr(R_REFRESH, 32'h0);
            reg_peek(R_REFRESH);
            for (int i = 2; i < R_COUNT; i++)
            begin
                for (int b = 0; b < R_BITS[i]; b++)
                begin
                    v = 32'h1 << b;
                    if (R_ALL[i] == R_TREFI && b < 8)
                        v = v | 32'h800;
                    reg_wr(R_ALL[i], v);
                    reg_peek(R_ALL[i]);
                end
            end
            for (int b = 0; b < 12; b++)
            begin
                reg_wr(12'(1 << b), 32'h100);
                reg_peek(12'(1 << b));
            end
            read_all();
            hard_reset();
            read_all();
        endtask:scenario

    endclass:apb_register_map_vseq

    // Used by ddr5_test_pkg.
    class apb_strobes_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_strobes_vseq)

        // Constructs the sequence.
        function new (string name = "apb_strobes_vseq");
            super.new(name);
        endfunction:new

        // All strobe values on every writable register, and Start without strobe 0.
        virtual task scenario ();
            for (int i = 2; i < R_COUNT; i++)
            begin
                for (int s = 0; s < 16; s++)
                begin
                    reg_wr(R_ALL[i], 32'hFFFF_FFFF);
                    reg_wr(R_ALL[i], 32'hA5A5_A5A5, 4'(s));
                    reg_peek(R_ALL[i]);
                end
            end
            reg_wr(R_CTRL, 32'h1, 4'hE);
            reg_peek(R_CTRL);
            reg_wr(R_TRC, 25);
            reg_peek(R_TRC);
            reg_peek(R_STATUS);
        endtask:scenario

    endclass:apb_strobes_vseq

    // Used by ddr5_test_pkg.
    class apb_errors_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_errors_vseq)

        // Constructs the sequence.
        function new (string name = "apb_errors_vseq");
            super.new(name);
        endfunction:new

        // Every error cause for reads and writes, with good transfers beside them.
        task causes ();
            bit [11:0] aligned [4];
            aligned = '{R_CTRL, R_STATUS, R_TRC, 12'h100};
            for (int a = 0; a < 4096; a += 4)
            begin
                if (!(a inside {[0:8], [16:48], [64:92]}))
                begin
                    reg_peek(12'(a));
                    reg_wr(12'(a), 32'hFFFF_FFFF);
                    reg_peek(R_TRC);
                end
            end
            reg_wr(R_STATUS, 32'hFFFF_FFFF);
            reg_peek(R_STATUS);
            for (int o = 1; o < 4; o++)
            begin
                foreach (aligned[i])
                begin
                    reg_peek(aligned[i] + 12'(o));
                    reg_wr(aligned[i] + 12'(o), 32'h1);
                    reg_peek(aligned[i]);
                end
            end
        endtask:causes

        // The error causes before Start and after it.
        virtual task scenario ();
            causes();
            reg_wr(R_TRC, 22);
            reg_peek(R_TRC);
            bring_up();
            causes();
        endtask:scenario

    endclass:apb_errors_vseq

    // Used by ddr5_test_pkg.
    class apb_lock_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_lock_vseq)

        // Constructs the sequence.
        function new (string name = "apb_lock_vseq");
            super.new(name);
        endfunction:new

        // Writes every register after Start and reads it back.
        task locked ();
            for (int i = 0; i < R_COUNT; i++)
            begin
                reg_wr(R_ALL[i], R_RESET[i] + 3);
                reg_peek(R_ALL[i]);
            end
            reg_wr(R_REFRESH, 32'h0);
            reg_peek(R_REFRESH);
        endtask:locked

        // Every register before Start, in the initialization and after Ready.
        virtual task scenario ();
            for (int i = 2; i < R_COUNT; i++)
            begin
                reg_wr(R_ALL[i], R_RESET[i] + 1);
                reg_peek(R_ALL[i]);
            end
            reg_wr(R_REFRESH, 32'h0);
            start_init();
            locked();
            wait_ready();
            locked();
        endtask:scenario

    endclass:apb_lock_vseq

    // Used by ddr5_test_pkg.
    class ddr_init_real_times_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_init_real_times_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_init_real_times_vseq");
            super.new(name);
        endfunction:new

        // The whole initialization with the reset values of all registers and the full device times, then with both long times one clock longer.
        virtual task scenario ();
            p_sequencer.phy_vif.ShortInit = 0;
            reg_wr(R_CTRL, 32'h1);
            wait_ready(1000, 3000);
            rw(32'h40);
            hard_reset();
            reg_wr(R_TINIT1, R_RESET[3] + 1);
            reg_wr(R_TINIT3, R_RESET[4] + 1);
            reg_wr(R_CTRL, 32'h1);
            wait_ready(1000, 3000);
            rw(32'h40);
        endtask:scenario

    endclass:ddr_init_real_times_vseq

    // Used by ddr5_test_pkg.
    class ddr_init_sequence_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_init_sequence_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_init_sequence_vseq");
            super.new(name);
        endfunction:new

        // Traffic directly after Ready, then reads and writes of one bank.
        task use_device ();
            rw(32'h0);
            fill(32'h8000, 64);
            same_bank(32'h0, 4);
            drain();
        endtask:use_device

        // Polls the status without pause until Ready and checks that every lasting state code was seen.
        task watch_codes ();
            int unsigned need [7];
            bit [11:0] seen;
            bit rdy;
            bit [3:0] code;
            need = '{1, 2, 3, 5, 6, 7, 9};
            seen = '0;
            repeat (20000)
            begin
                get_state(rdy, code);
                if (code < 12)
                    seen[code] = 1'b1;
                if (rdy)
                    break;
            end
            foreach (need[i])
            begin
                if (!seen[need[i]])
                    `uvm_error(get_type_name(), $sformatf("state code %0d was never seen", need[i]))
            end
        endtask:watch_codes

        // Reset values, long visible states, then a short training with the longest DLL lock time.
        virtual task scenario ();
            wait_dfi(500);
            reg_peek(R_STATUS);
            bring_up();
            use_device();
            hard_reset();
            p_sequencer.phy_vif.TrainDelay[0] = 200;
            p_sequencer.phy_vif.TrainDelay[1] = 200;
            reg_wr(R_TMRW, 31);
            reg_wr(R_TMRD, 31);
            reg_wr(R_TXPR, 200);
            start_init(420, 300);
            watch_codes();
            use_device();
            hard_reset();
            p_sequencer.phy_vif.TrainDelay[0] = 1;
            p_sequencer.phy_vif.TrainDelay[1] = 1;
            reg_wr(R_TDLLK, 511);
            reg_wr(R_TZQLAT, 20);
            reg_wr(R_TZQCAL, 410);
            bring_up();
            use_device();
        endtask:scenario

    endclass:ddr_init_sequence_vseq

    // Used by ddr5_test_pkg.
    class ddr_training_handshake_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_training_handshake_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_training_handshake_vseq");
            super.new(name);
        endfunction:new

        // Both training stages with early to very late done and a slow fall of done.
        virtual task scenario ();
            int unsigned rise [4];
            int unsigned fall [4];
            rise = '{1, 20, 200, 2000};
            fall = '{1, 2, 400, 40};
            foreach (rise[i])
            begin
                p_sequencer.phy_vif.TrainLast = i + 1;
                for (int s = 0; s < 2; s++)
                begin
                    p_sequencer.phy_vif.TrainDelay[s] = rise[i];
                    p_sequencer.phy_vif.TrainFall[s] = fall[i];
                end
                bring_up();
                rw(32'h0);
                hard_reset();
            end
        endtask:scenario

    endclass:ddr_training_handshake_vseq

    // Used by ddr5_test_pkg.
    class ddr_training_no_end_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_training_no_end_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_training_no_end_vseq");
            super.new(name);
        endfunction:new

        // A training that never ends, in each stage: not Ready, the state shows it and accesses are refused.
        virtual task scenario ();
            bit rdy;
            bit [3:0] code;
            for (int s = 0; s < 2; s++)
            begin
                p_sequencer.phy_vif.TrainHang[s] = 1;
                start_init();
                wait_dfi(4000);
                repeat (3)
                begin
                    get_state(rdy, code);
                    if (rdy || code != (s == 0 ? 6 : 9))
                        `uvm_error(get_type_name(), $sformatf("stage %0d never ends but Ready=%0d state=%0d", s + 1, rdy, code))
                    wr(32'h0);
                    rd(32'h0);
                    drain();
                    wait_dfi(500);
                end
                hard_reset();
                p_sequencer.phy_vif.TrainHang[s] = 0;
            end
            bring_up();
            rw(32'h0);
        endtask:scenario

    endclass:ddr_training_no_end_vseq

    // Used by ddr5_test_pkg.
    class ddr_cmd_encoding_walk_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_cmd_encoding_walk_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_cmd_encoding_walk_vseq");
            super.new(name);
        endfunction:new

        // Every command with each block address bit alone and each bit clear in an all ones address.
        virtual task scenario ();
            bring_up();
            for (int b = 5; b < 31; b++)
            begin
                rw(32'h1 << b);
                rw(32'h7FFF_FFE0 ^ (32'h1 << b));
            end
            rw(32'h0);
            rw(32'h7FFF_FFE0);
            wait_ref(2);
        endtask:scenario

    endclass:ddr_cmd_encoding_walk_vseq

    // Used by ddr5_test_pkg.
    class ddr_address_walk_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_address_walk_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_address_walk_vseq");
            super.new(name);
        endfunction:new

        // Every bank, the first and last location and each address bit alone, written first and then read back.
        virtual task scenario ();
            bit [31:0] at [$];
            at.push_back(32'h0);
            at.push_back(32'h7FFF_FFE0);
            for (int b = 5; b < 31; b++)
            begin
                at.push_back(32'h1 << b);
            end
            for (int g = 0; g < 4; g++)
            begin
                for (int a = 0; a < 4; a++)
                begin
                    at.push_back(32'h0010_0000 + (g << 5) + (a << 13));
                end
            end
            bring_up();
            foreach (at[i])
            begin
                wr(at[i]);
            end
            drain();
            foreach (at[i])
            begin
                rd(at[i]);
            end
            drain();
            for (int b = 0; b < 5; b++)
            begin
                rw(32'h40 + (32'h1 << b), 0, 0);
            end
            wr(32'h4000);
            drain();
            rd(32'h8000_4000);
            wr(32'h8000_8040);
            drain();
            rd(32'h8040);
        endtask:scenario

    endclass:ddr_address_walk_vseq

    // Used by ddr5_test_pkg.
    class ddr_same_bank_min_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_same_bank_min_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_same_bank_min_vseq");
            super.new(name);
        endfunction:new

        // Full queues of requests to one bank: mixed, only writes, only reads and alternating pairs.
        virtual task scenario ();
            bring_up();
            for (int r = 0; r < 4; r++)
            begin
                fill(r * 32'h8000, 256);
            end
            same_bank(32'h0, 48);
            drain();
            for (int k = 0; k < 24; k++)
            begin
                wr((k % 2) * 32'h8000);
            end
            drain();
            for (int k = 0; k < 24; k++)
            begin
                rd((k % 2) * 32'h8000, 0);
            end
            drain();
            pairs(32'h0, 32'h80, 12);
            pairs(32'h0, 32'h8000, 12);
            hard_reset();
            reg_wr(R_TRDA, 60);
            bring_up();
            fill(32'h0, 512);
            rd(32'h0, 16 * BL - 1);
            drain();
        endtask:scenario

    endclass:ddr_same_bank_min_vseq

    // Used by ddr5_test_pkg.
    class ddr_turnaround_pairs_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_turnaround_pairs_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_turnaround_pairs_vseq");
            super.new(name);
        endfunction:new

        // READ, WRITE and ACT pairs in the same bank, another bank of the group and another group.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 2048);
            fill(32'h2000, 128);
            pairs(32'h0, 32'h80, 16);
            pairs(32'h0, 32'h2000, 16);
            pairs(32'h0, 32'h20, 16);
            repeat (4)
            begin
                wr(32'h0, 255);
                rd(32'h0, 255);
            end
        endtask:scenario

    endclass:ddr_turnaround_pairs_vseq

    // Used by ddr5_test_pkg.
    class ddr_register_times_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_register_times_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_register_times_vseq");
            super.new(name);
        endfunction:new

        // Command pairs that each timing register limits, over several refreshes.
        task exercise ();
            int unsigned target;
            fill(32'h0, 128);
            fill(32'h8000, 128);
            target = ddr5_ref_count + 4;
            for (int k = 0; k < 200 && ddr5_ref_count < target; k++)
            begin
                same_bank(32'h0, 8);
                drain();
                pairs(32'h0, 32'h20, 4);
                pairs(32'h0, 32'h2000, 4);
            end
        endtask:exercise

        // Every timing register at its reset value, then at a larger one.
        virtual task scenario ();
            bring_up();
            exercise();
            hard_reset();
            reg_wr(R_TXPR, 200);
            reg_wr(R_TMRW, 6);
            reg_wr(R_TMRD, 14);
            reg_wr(R_TZQCAL, 450);
            reg_wr(R_TZQLAT, 24);
            reg_wr(R_TDLLK, 500);
            reg_wr(R_TRCD, 14);
            reg_wr(R_TRC, 36);
            reg_wr(R_TRDA, 24);
            reg_wr(R_TWRA, 48);
            reg_wr(R_TWTRL, 24);
            reg_wr(R_TWTRS, 18);
            reg_wr(R_TRFC1, 240);
            reg_wr(R_TREFI, 900);
            bring_up();
            exercise();
        endtask:scenario

    endclass:ddr_register_times_vseq

    // Used by ddr5_test_pkg.
    class ddr_long_times_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_long_times_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_long_times_vseq");
            super.new(name);
        endfunction:new

        // Bank and bank group times near their largest values in all banks, then one refresh interval longer than 4096 clocks.
        virtual task scenario ();
            reg_wr(R_TRCD, 40);
            reg_wr(R_TRC, 63);
            reg_wr(R_TRDA, 48);
            reg_wr(R_TWRA, 63);
            reg_wr(R_TWTRL, 60);
            reg_wr(R_TWTRS, 48);
            bring_up();
            for (int b = 0; b < 16; b++)
            begin
                wr(32'h0010_0000 + ((b % 4) << 5) + ((b / 4) << 13));
                rd(32'h0010_0000 + (((b + 1) % 4) << 5) + ((b / 4) << 13));
                same_bank(((b % 4) << 5) + ((b / 4) << 13), 2);
            end
            drain();
            hard_reset();
            reg_wr(R_TREFI, 2060);
            reg_wr(R_REFRESH, 32'h1);
            bring_up();
            wait_dfi(2000);
            wait_ref(1);
            rw(32'h0);
        endtask:scenario

    endclass:ddr_long_times_vseq

    // Used by ddr5_test_pkg.
    class ddr_dll_wait_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_dll_wait_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_dll_wait_vseq");
            super.new(name);
        endfunction:new

        // Holds the initialization in the wait for the DLL lock time, reads its status there, resets there and starts again.
        virtual task scenario ();
            bit rdy;
            bit [3:0] code;
            p_sequencer.phy_vif.TrainDelay[0] = 0;
            repeat (3)
            begin
                reg_wr(R_TDLLK, 511);
                start_init();
                repeat (8000)
                begin
                    get_state(rdy, code);
                    if (code >= 8)
                        break;
                end
                if (code != 8)
                    `uvm_error(get_type_name(), $sformatf("state 8 not seen, state %0d", code))
                hard_reset();
                get_state(rdy, code);
            end
            reg_wr(R_TDLLK, 511);
            start_init();
            wait_ready(0, 20000);
            rw(32'h0);
        endtask:scenario

    endclass:ddr_dll_wait_vseq

    // Used by ddr5_test_pkg.
    class ddr_init_time_bits_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_init_time_bits_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_init_time_bits_vseq");
            super.new(name);
        endfunction:new

        // Loads the two long initialization times with every bit set and with 1, and resets soon after each load; the device reset is low for 1 us before the short time.
        virtual task scenario ();
            start_init(32'h1F_FFFF, 100);
            wait_dfi(40);
            hard_reset();
            start_init(420, 32'h1F_FFFF);
            wait_dfi(600);
            hard_reset();
            wait_dfi(500);
            start_init(1, 32'h1F_FFFF);
            wait_dfi(40);
            hard_reset();
            bring_up();
            rw(32'h0);
        endtask:scenario

    endclass:ddr_init_time_bits_vseq

    // Used by ddr5_test_pkg.
    class axi_ready_edge_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_ready_edge_vseq)

        // Constructs the sequence.
        function new (string name = "axi_ready_edge_vseq");
            super.new(name);
        endfunction:new

        // Sweeps an address over the clocks around the first status read that shows Ready; address bit 31 changes on both channels.
        virtual task scenario ();
            int unsigned target;
            bit [31:0] a;
            for (int d = 0; d < 32; d++)
            begin
                target = ddr5_ref_count + 1;
                start_init();
                repeat (8000)
                begin
                    if (ddr5_ref_count >= target)
                        break;
                    wait_dfi(1);
                end
                wait_dfi(300);
                a = 32'h40 + ((d % 4 < 2) ? 32'h8000_0000 : 32'h0);
                fork
                    wait_ready();
                    begin
                        clocks(d);
                        if (d % 2 == 0)
                            wr(a);
                        else
                            rd(a, 0, 0);
                    end
                join
                drain();
                rw(a ^ 32'h8000_0000);
                hard_reset();
            end
        endtask:scenario

    endclass:axi_ready_edge_vseq

    // Used by ddr5_test_pkg.
    class ddr_burst_data_order_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_burst_data_order_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_burst_data_order_vseq");
            super.new(name);
        endfunction:new

        // Writes one block in which every byte holds its own position.
        task numbered (bit [31:0] a);
            axi_item it;
            it = mk(1'b1, a, BL - 1);
            foreach (it.wdata[n])
            begin
                for (int l = 0; l < AXI_DB; l++)
                begin
                    it.wdata[n][8*l +: 8] = 8'(a[11:5] * 32 + n * AXI_DB + l);
                end
            end
            send(it);
        endtask:numbered

        // Single, consecutive and read after write blocks with a different value in every beat.
        virtual task scenario ();
            bring_up();
            numbered(32'h0);
            drain();
            rd(32'h0);
            drain();
            for (int k = 1; k < 9; k++)
            begin
                numbered(k * 32);
            end
            drain();
            read_back(32'h20, 256);
            for (int k = 0; k < 8; k++)
            begin
                rd(k * 32);
                numbered(32'h200 + k * 32);
            end
            drain();
            read_back(32'h200, 256);
        endtask:scenario

    endclass:ddr_burst_data_order_vseq

    // Used by ddr5_test_pkg.
    class ddr_mask_walk_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_mask_walk_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_mask_walk_vseq");
            super.new(name);
        endfunction:new

        // Writes one block with a strobe mask and reads it back.
        task masked (bit [31:0] m);
            axi_item it;
            it = mk(1'b1, 32'h0, BL - 1);
            set_strobes(it, m);
            send(it);
            drain();
            rd(32'h0);
            drain();
        endtask:masked

        // One masked byte and one written byte at each position, and every strobe count from 0 to 32.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 32);
            for (int i = 0; i < 32; i++)
            begin
                masked(~(32'h1 << i));
                masked(32'h1 << i);
            end
            for (int n = 0; n <= 32; n++)
            begin
                masked(32'((64'd1 << n) - 1));
            end
        endtask:scenario

    endclass:ddr_mask_walk_vseq

    // Used by ddr5_test_pkg.
    class ddr_write_blocks_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_write_blocks_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_write_blocks_vseq");
            super.new(name);
        endfunction:new

        // Bursts inside and across blocks, returns to a block, empty blocks, two writes of one block and a full queue.
        virtual task scenario ();
            axi_item it;
            bring_up();
            fill(32'h0, 512);
            rw(32'h0, 1);
            rw(32'h10, 2 * BL - 1);
            rw(32'h0, 15, LOG, B_FIXED);
            rw(32'h40 + AXI_DB, 15, LOG, B_WRAP);
            read_back(32'h0, 512);
            it = mk(1'b1, 32'h0, 3 * BL - 1);
            foreach (it.wstrb[n])
            begin
                if (n >= BL && n < 2 * BL)
                    it.wstrb[n] = '0;
            end
            send(it);
            drain();
            it = mk(1'b1, 32'h0, 2 * BL - 1);
            foreach (it.wstrb[n])
            begin
                it.wstrb[n] = '0;
            end
            send(it);
            drain();
            read_back(32'h0, 96);
            repeat (8)
            begin
                it = mk(1'b1, 32'h80, 0);
                send(it);
                it = mk(1'b1, 32'h80 + AXI_DB, 0);
                send(it);
            end
            drain();
            read_back(32'h80, 32);
            for (int k = 0; k < 6; k++)
            begin
                it = mk(1'b1, 32'h1000 + k * 32'h800, 255);
                it.w_gap = (k == 5) ? 20 : 0;
                send(it);
                rd(32'h1000 + k * 32'h800, 0);
            end
            drain();
            for (int k = 0; k < 24; k++)
            begin
                wr((k % 4) * 32'h8000);
            end
            rd(32'h18000);
            drain();
        endtask:scenario

    endclass:ddr_write_blocks_vseq

    // Used by ddr5_test_pkg.
    class ddr_queue_order_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_queue_order_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_queue_order_vseq");
            super.new(name);
        endfunction:new

        // Checks that reads are not granted three times in a row while a long write still waits.
        function void check_turns ();
            int first_w;
            int last_w;
            int first_r;
            int last_r;
            int run;
            first_w = -1;
            first_r = -1;
            last_w = -1;
            last_r = -1;
            foreach (ddr5_push_log[i])
            begin
                if (ddr5_push_log[i])
                begin
                    if (first_w < 0)
                        first_w = i;
                    last_w = i;
                end
                else
                begin
                    if (first_r < 0)
                        first_r = i;
                    last_r = i;
                end
            end
            if (first_w < 0 || first_r < 0)
            begin
                `uvm_error(get_type_name(), "no read or no write request was queued")
                return;
            end
            run = 0;
            for (int i = (first_w > first_r ? first_w : first_r); i <= (last_w < last_r ? last_w : last_r); i++)
            begin
                run = ddr5_push_log[i] ? 0 : run + 1;
                if (run == 3)
                    `uvm_error(get_type_name(), $sformatf("three reads in a row at request %0d while a write waits", i))
            end
        endfunction:check_turns

        // Long reads and writes against a slow device, then short requests to the same and to other banks.
        virtual task scenario ();
            reg_wr(R_TRCD, 63);
            bring_up();
            fill(32'h20_0000, 2048);
            repeat (3)
            begin
                ddr5_push_log.delete();
                wr(32'h10_0000, 255);
                rd(32'h20_0000, 255);
                drain();
                check_turns();
            end
            for (int k = 0; k < 32; k++)
            begin
                wr(32'h20_0000 + (k % 5) * 32'h20 + (k % 3) * 32'h2000);
                rd(32'h20_0000 + (k % 3) * 32'h20 + (k % 5) * 32'h2000);
            end
        endtask:scenario

    endclass:ddr_queue_order_vseq

    // Used by ddr5_test_pkg.
    class ddr_credit_limit_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_credit_limit_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_credit_limit_vseq");
            super.new(name);
        endfunction:new

        // Many more than four read blocks with a stalled read channel, with a short and a long PHY delay.
        virtual task scenario ();
            int unsigned delays [3];
            delays = '{0, 4, 60};
            bring_up();
            fill(32'h0, 2048);
            foreach (delays[i])
            begin
                p_sequencer.phy_vif.RdDelay = delays[i];
                p_sequencer.axi_vif.r_hold = 1;
                rd(32'h0, 255);
                rd(32'h400, 255);
                wait_dfi(3000);
                p_sequencer.axi_vif.r_hold = 0;
                drain();
            end
        endtask:scenario

    endclass:ddr_credit_limit_vseq

    // Used by ddr5_test_pkg.
    class ddr_stalled_read_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_stalled_read_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_stalled_read_vseq");
            super.new(name);
        endfunction:new

        // A read stalled for several refresh intervals: writes end and refreshes go on.
        virtual task scenario ();
            axi_item r;
            axi_item w;
            int unsigned refs;
            bring_up();
            fill(32'h0, 2048);
            repeat (2)
            begin
                p_sequencer.axi_vif.r_hold = 1;
                r = mk(1'b0, 32'h0, 255);
                send(r);
                wait_dfi(500);
                refs = ddr5_ref_count;
                for (int k = 0; k < 8; k++)
                begin
                    w = mk(1'b1, 32'h4000 + k * 32'h80, 4 * BL - 1);
                    send(w);
                    wait_done(w);
                end
                wait_dfi(3000);
                if (ddr5_ref_count < refs + 3)
                    `uvm_error(get_type_name(), "refresh stopped while a read was stalled")
                p_sequencer.axi_vif.r_hold = 0;
                drain();
            end
        endtask:scenario

    endclass:ddr_stalled_read_vseq

    // Used by ddr5_test_pkg.
    class ddr_read_delay_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_read_delay_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_read_delay_vseq");
            super.new(name);
        endfunction:new

        // Long and short reads with a short, a long and a changing PHY read delay.
        virtual task scenario ();
            int unsigned delays [7];
            delays = '{0, 1, 4, 17, 60, 30, 3};
            bring_up();
            fill(32'h0, 2048);
            foreach (delays[i])
            begin
                p_sequencer.phy_vif.RdWordGap = (i % 3 == 0) ? 0 : (i % 3 == 1) ? 1 : 5;
                p_sequencer.phy_vif.RdDelay = delays[i];
                p_sequencer.phy_vif.RdDelayRandom = (i >= 5);
                rd(32'h0, 255);
                for (int k = 0; k < 8; k++)
                begin
                    rd(k * 32'h40);
                end
                drain();
            end
        endtask:scenario

    endclass:ddr_read_delay_vseq

    // Used by ddr5_test_pkg.
    class ddr_refresh_interval_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_refresh_interval_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_refresh_interval_vseq");
            super.new(name);
        endfunction:new

        // Counts the REFab of eight idle intervals and then keeps the port busy for several more.
        task measure (int unsigned interval);
            int unsigned refs;
            refs = ddr5_ref_count;
            wait_dfi(8 * interval);
            if (ddr5_ref_count - refs < 7 || ddr5_ref_count - refs > 9)
                `uvm_error(get_type_name(), $sformatf("%0d REFab in eight intervals of %0d clocks", ddr5_ref_count - refs, interval))
            refs = ddr5_ref_count;
            for (int k = 0; k < 500 && ddr5_ref_count < refs + 5; k++)
            begin
                same_bank(32'h0, 4);
                wr(32'h1000, 63);
                rd(32'h1000, 63);
                drain();
            end
        endtask:measure

        // Both refresh rates, idle and loaded.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 256);
            measure(780);
            wait_ref(1);
            wait_dfi(100);
            reg_wr(R_REFRESH, 32'h1);
            wait_ref(1);
            measure(1560);
            wait_ref(1);
            wait_dfi(100);
            reg_wr(R_REFRESH, 32'h0);
            wait_ref(2);
            measure(780);
        endtask:scenario

    endclass:ddr_refresh_interval_vseq

    // Used by ddr5_test_pkg.
    class ddr_refresh_rate_change_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_refresh_rate_change_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_refresh_rate_change_vseq");
            super.new(name);
        endfunction:new

        // Changes the rate a number of clocks after a REFab.
        task change (int unsigned after_ref, bit slow);
            wait_ref(1);
            wait_dfi(after_ref);
            reg_wr(R_REFRESH, 32'(slow));
        endtask:change

        // Both directions of the rate change, early and late in an interval, idle and busy.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 256);
            for (int k = 0; k < 2; k++)
            begin
                change(60, 1'b1);
                change(900, 1'b0);
                change(600, 1'b1);
                change(60, 1'b0);
                wait_ref(2);
                repeat (8)
                begin
                    wr(32'h1000, 255);
                    rd(32'h1000, 255);
                end
            end
            wait_ref(3);
        endtask:scenario

    endclass:ddr_refresh_rate_change_vseq

    // Used by ddr5_test_pkg.
    class ddr_refresh_under_load_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_refresh_under_load_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_refresh_under_load_vseq");
            super.new(name);
        endfunction:new

        // Full load and read stalls over many short refresh intervals.
        virtual task scenario ();
            int unsigned target;
            reg_wr(R_TREFI, 330);
            bring_up();
            fill(32'h0, 1024);
            target = ddr5_ref_count + 40;
            for (int k = 0; k < 2000 && ddr5_ref_count < target; k++)
            begin
                same_bank(32'h0, 4);
                wr(32'($urandom_range(0, 31) * 32));
                rd(32'($urandom_range(0, 31) * 32), 3 * BL - 1);
                if (k % 8 == 0)
                begin
                    p_sequencer.axi_vif.r_hold = 1;
                    wait_dfi($urandom_range(100, 600));
                    p_sequencer.axi_vif.r_hold = 0;
                end
                drain();
                wait_dfi($urandom_range(0, 30));
            end
        endtask:scenario

    endclass:ddr_refresh_under_load_vseq

    // Used by ddr5_test_pkg.
    class ddr_reset_each_state_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_reset_each_state_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_reset_each_state_vseq");
            super.new(name);
        endfunction:new

        // Reset in each initialization state, at many points of the traffic, in a refresh and twice in a row.
        virtual task scenario ();
            bit rdy;
            bit [3:0] code;
            for (int s = 1; s <= 10; s++)
            begin
                start_init();
                repeat (8000)
                begin
                    get_state(rdy, code);
                    if (rdy || code >= s)
                        break;
                end
                if (s % 2 == 0)
                    stopped_reset();
                else
                    hard_reset();
            end
            for (int k = 0; k < 12; k++)
            begin
                bring_up();
                rw(32'h0);
                same_bank(32'h0, 4);
                wait_dfi(k * 11 + 1);
                if (k % 2 == 1)
                    stopped_reset();
                else
                    hard_reset();
            end
            bring_up();
            wait_ref(1);
            wait_dfi(5);
            hard_reset();
            hard_reset();
            bring_up();
            rw(32'h0);
        endtask:scenario

    endclass:ddr_reset_each_state_vseq

    // Used by ddr5_test_pkg.
    class ddr_reset_stale_read_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_reset_stale_read_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_reset_stale_read_vseq");
            super.new(name);
        endfunction:new

        // Reset before, during and after the PHY answer of reads; the first new reads must return their own data.
        virtual task scenario ();
            for (int k = 0; k < 10; k++)
            begin
                p_sequencer.phy_vif.RdDelay = 100;
                bring_up();
                fill(32'h0, 128);
                fill(32'h4000, 128);
                rd(32'h0, 4 * BL - 1);
                wait_dfi(k * 17 + 2);
                hard_reset();
                bring_up();
                rd(32'h4000, 4 * BL - 1);
                drain();
                rd(32'h0, 4 * BL - 1);
                drain();
                hard_reset();
            end
            for (int n = 1; n <= 4; n++)
            begin
                p_sequencer.phy_vif.RdDelay = 100;
                p_sequencer.phy_vif.RdWordGap = 0;
                bring_up();
                fill(32'h0, 128);
                p_sequencer.axi_vif.r_hold = 1;
                rd(32'h0, n * BL - 1);
                repeat (2000)
                begin
                    wait_dfi(1);
                    if (p_sequencer.phy_vif.pck.DfiRdValid === 1'b1)
                        break;
                end
                hard_reset();
            end
        endtask:scenario

    endclass:ddr_reset_stale_read_vseq

    // Used by ddr5_test_pkg.
    class ddr_ready_order_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_ready_order_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_ready_order_vseq");
            super.new(name);
        endfunction:new

        // Sends accesses directly after the status shows Ready; none may be refused.
        virtual task scenario ();
            bit up;
            repeat (12)
            begin
                start_init();
                up = 0;
                fork
                    begin
                        wait_ready(0, 20000);
                        up = 1;
                    end
                    while (!up)
                    begin
                        wr(32'h200, 0);
                        rd(32'h100, 0);
                        drain();
                    end
                join
                wr(32'h0);
                rd(32'h100);
                drain();
                rd(32'h0);
                drain();
                hard_reset();
            end
        endtask:scenario

    endclass:ddr_ready_order_vseq

    // Used by ddr5_test_pkg.
    class ddr_clock_ratios_vseq extends ddr5_base_seq;

        `uvm_object_utils(ddr_clock_ratios_vseq)

        // Constructs the sequence.
        function new (string name = "ddr_clock_ratios_vseq");
            super.new(name);
        endfunction:new

        // Traffic, register reads and rate changes together.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 4096);
            fork
                repeat (20)
                begin
                    random_traffic(32'h0, 4096, 8, 1'b1);
                    wr(32'h0, 255);
                    rd(32'h0, 255);
                    drain();
                end
                repeat (30)
                begin
                    wait_dfi($urandom_range(20, 600));
                    reg_wr(R_REFRESH, $urandom_range(0, 1));
                    reg_peek(R_STATUS);
                    reg_peek(R_TREFI);
                end
            join
        endtask:scenario

    endclass:ddr_clock_ratios_vseq

    // Used by ddr5_test_pkg.
    class axi_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_rand_vseq)

        // Constructs the sequence.
        function new (string name = "axi_rand_vseq");
            super.new(name);
        endfunction:new

        // Random legal bursts of all kinds in two regions.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 4096);
            fill(32'h7FFF_F000, 4096);
            random_traffic(32'h0, 4096, 200);
            junk = 1;
            random_traffic(32'h7FFF_F000, 4096, 200);
            p_sequencer.phy_vif.GlitchAxi = 1;
            random_traffic(32'h0, 128, 100);
        endtask:scenario

    endclass:axi_rand_vseq

    // Used by ddr5_test_pkg.
    class axi_stall_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(axi_stall_rand_vseq)

        // Constructs the sequence.
        function new (string name = "axi_stall_rand_vseq");
            super.new(name);
        endfunction:new

        // Random bursts with random stalls on every channel and a random PHY delay.
        virtual task scenario ();
            bring_up();
            fill(32'h0, 4096);
            p_sequencer.phy_vif.RdDelayRandom = 1;
            p_sequencer.phy_vif.GlitchAxi = 1;
            repeat (8)
            begin
                p_sequencer.phy_vif.RdWordGap = $urandom_range(0, 4);
                p_sequencer.phy_vif.RdDelay = $urandom_range(0, 40);
                random_traffic(32'h0, 4096, 40, 1'b1);
            end
        endtask:scenario

    endclass:axi_stall_rand_vseq

    // Used by ddr5_test_pkg.
    class hazard_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(hazard_rand_vseq)

        // Constructs the sequence.
        function new (string name = "hazard_rand_vseq");
            super.new(name);
        endfunction:new

        // Many partial writes and reads of four blocks, overlapped and in sequence.
        virtual task scenario ();
            axi_item it;
            bring_up();
            fill(32'h0, 128);
            repeat (300)
            begin
                it = mk(1'($urandom()), 32'($urandom_range(0, 3) * 32), BL - 1);
                if (it.write)
                    set_strobes(it, $urandom());
                send(it);
                if ($urandom_range(0, 1) == 1)
                    drain();
            end
        endtask:scenario

    endclass:hazard_rand_vseq

    // Used by ddr5_test_pkg.
    class apb_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(apb_rand_vseq)

        // Constructs the sequence.
        function new (string name = "apb_rand_vseq");
            super.new(name);
        endfunction:new

        // Random register accesses; no field gets zero and Start is never set here.
        task accesses (int unsigned n);
            bit [11:0] a;
            bit [31:0] d;
            bit [31:0] unused;
            repeat (n)
            begin
                a = ($urandom_range(0, 9) < 8) ? R_ALL[$urandom_range(0, R_COUNT - 1)] : 12'($urandom());
                d = $urandom() | 32'h0101_0101;
                if (a == R_CTRL)
                    d[0] = 1'b0;
                apb_xfer(1'($urandom()), a, d, 4'($urandom()), $urandom_range(0, 3), unused);
            end
        endtask:accesses

        // Random accesses before Start and with the registers locked.
        virtual task scenario ();
            repeat (3)
            begin
                accesses(300);
                p_sequencer.phy_vif.ApbOther = 1;
                wait_dfi(500);
                read_all();
                accesses(100);
                p_sequencer.phy_vif.ApbOther = 0;
                read_all();
                hard_reset();
                reg_wr(R_CTRL, 32'h1);
                accesses(150);
                hard_reset();
                read_all();
            end
        endtask:scenario

    endclass:apb_rand_vseq

    // Used by ddr5_test_pkg.
    class init_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(init_rand_vseq)

        // Constructs the sequence.
        function new (string name = "init_rand_vseq");
            super.new(name);
        endfunction:new

        // Random legal register values, training delays and AXI traffic during the initialization.
        virtual task scenario ();
            repeat (4)
            begin
                for (int s = 0; s < 2; s++)
                begin
                    p_sequencer.phy_vif.TrainDelay[s] = $urandom_range(1, 1500);
                    p_sequencer.phy_vif.TrainFall[s] = $urandom_range(1, 50);
                end
                p_sequencer.phy_vif.TrainLast = $urandom_range(0, 4);
                reg_wr(R_TINIT4, $urandom_range(800, 900));
                reg_wr(R_TXPR, $urandom_range(119, 200));
                reg_wr(R_TMRW, $urandom_range(2, 8));
                reg_wr(R_TMRD, $urandom_range(7, 15));
                reg_wr(R_TZQCAL, $urandom_range(401, 450));
                reg_wr(R_TZQLAT, $urandom_range(13, 20));
                reg_wr(R_TDLLK, $urandom_range(257, 511));
                reg_wr(R_TRFC1, $urandom_range(118, 160));
                reg_wr(R_TREFI, $urandom_range(330, 780));
                start_init($urandom_range(420, 600), $urandom_range(1, 300));
                repeat (6)
                begin
                    wait_dfi($urandom_range(0, 600));
                    wr(32'h0);
                    rd(32'h0);
                    drain();
                    reg_peek(R_STATUS);
                end
                wait_ready();
                rw(32'h0);
                hard_reset();
            end
        endtask:scenario

    endclass:init_rand_vseq

    // Used by ddr5_test_pkg.
    class timing_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(timing_rand_vseq)

        // Constructs the sequence.
        function new (string name = "timing_rand_vseq");
            super.new(name);
        endfunction:new

        // Random requests to few banks and rows with random timing registers.
        virtual task scenario ();
            bit [31:0] a;
            bit [31:0] bank [2];
            axi_item it;
            repeat (4)
            begin
                reg_wr(R_TRCD, $urandom_range(7, 12));
                reg_wr(R_TRC, $urandom_range(20, 30));
                reg_wr(R_TRDA, $urandom_range(10, 16));
                reg_wr(R_TWRA, $urandom_range(27, 35));
                reg_wr(R_TWTRL, $urandom_range(12, 18));
                reg_wr(R_TWTRS, $urandom_range(9, 14));
                reg_wr(R_TRFC1, $urandom_range(118, 160));
                reg_wr(R_TREFI, $urandom_range(330, 780));
                bring_up();
                for (int k = 0; k < 300; k++)
                begin
                    if (k % 10 == 0)
                    begin
                        foreach (bank[i])
                        begin
                            bank[i] = 32'($urandom_range(0, 2) * 32'h2000 + $urandom_range(0, 3) * 32'h20);
                        end
                    end
                    a = bank[$urandom_range(0, 1)] + 32'($urandom_range(0, 1) * 32'h8000);
                    it = mk(1'($urandom()), a, BL - 1);
                    if (it.write && $urandom_range(0, 1) == 1)
                        set_strobes(it, $urandom());
                    send(it);
                    if ($urandom_range(0, 15) == 0)
                        drain();
                end
                drain();
                hard_reset();
            end
        endtask:scenario

    endclass:timing_rand_vseq

    // Used by ddr5_test_pkg.
    class refresh_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(refresh_rand_vseq)

        // Constructs the sequence.
        function new (string name = "refresh_rand_vseq");
            super.new(name);
        endfunction:new

        // Random load, rate changes and refresh intervals.
        virtual task scenario ();
            repeat (3)
            begin
                reg_wr(R_TREFI, $urandom_range(330, 780));
                bring_up();
                fill(32'h0, 4096);
                repeat (40)
                begin
                    random_traffic(32'h0, 4096, $urandom_range(1, 6), 1'($urandom()));
                    wait_dfi($urandom_range(0, 1000));
                    if ($urandom_range(0, 4) == 0)
                        reg_wr(R_REFRESH, $urandom_range(0, 1));
                end
                hard_reset();
            end
        endtask:scenario

    endclass:refresh_rand_vseq

    // Used by ddr5_test_pkg.
    class reset_rand_vseq extends ddr5_base_seq;

        `uvm_object_utils(reset_rand_vseq)

        // Constructs the sequence.
        function new (string name = "reset_rand_vseq");
            super.new(name);
        endfunction:new

        // Reset at a random time of random traffic, then more than four read blocks with a stall.
        virtual task scenario ();
            axi_item it;
            p_sequencer.phy_vif.GlitchApb = 1;
            repeat (10)
            begin
                bring_up();
                fill(32'h0, 512);
                repeat (12)
                begin
                    it = rand_item(32'h0, 512);
                    send(it);
                end
                wait_dfi($urandom_range(1, 600));
                if ($urandom_range(0, 1) == 1)
                    stopped_reset($urandom_range(20, 60));
                else
                    hard_reset($urandom_range(20, 60));
                bring_up();
                fill(32'h0, 512);
                p_sequencer.axi_vif.r_hold = 1;
                rd(32'h0, 8 * BL - 1);
                wait_dfi($urandom_range(100, 500));
                p_sequencer.axi_vif.r_hold = 0;
                drain();
                hard_reset();
            end
        endtask:scenario

    endclass:reset_rand_vseq

endpackage:ddr5_vseq_pkg

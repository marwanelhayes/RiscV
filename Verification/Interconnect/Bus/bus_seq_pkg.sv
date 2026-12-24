// Used by bus_test_pkg.
package bus_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import base_vseq_pkg::*;
    import axi_item_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_env and the bus virtual sequences: one handle per active agent.
    class bus_vsequencer extends base_vsequencer;

        `uvm_component_utils(bus_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "bus_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(axi_item) axi_sqr;

    endclass:bus_vsequencer

    // Used by bus_test.
    class bus_vseq extends base_vseq #(bus_vsequencer);

        `uvm_object_utils(bus_vseq)

        // Constructs the sequence.
        function new (string name = "bus_vseq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        virtual bus_interface vif;
        bus_item item;

        // Sends one item as a reset pulse, an access with a reset at its reset point, or an access with its overlapped write.
        task send (bus_item it);
            it.pair = it.ovl ? it.ovl_wr : null;
            if (!it.rst)
                reset(3);
            else if (it.rst_point != RP_NONE)
                send_with_reset(it);
            else
                send_on(p_sequencer.axi_sqr, it);
        endtask:send

        // Starts an access and resets the bus when the access reaches its reset point.
        task send_with_reset (bus_item it);
            bit done;
            fork
                begin
                    send_on(p_sequencer.axi_sqr, it);
                    done = 1;
                end
                begin
                    wait_reset_point(it, done);
                    if (done)
                        `uvm_error(get_type_name(), $sformatf("access finished before the reset point: addr=%h", it.addr))
                    else
                        reset(3, 1'b1);
                end
            join
        endtask:send_with_reset

        // Blocks until the access in flight reaches the reset point of the item, or is done.
        task wait_reset_point (bus_item it, ref bit done);
            int unsigned beats = 0;
            @(vif.pck);
            // Selects the event that places the reset.
            case (it.rst_point)
                RP_BEAT:
                begin
                    while (beats < it.rst_beat && !done)
                    begin
                        @(vif.pck);
                        if ((vif.pck.MRRValid && vif.pck.MRReady) || (vif.pck.MWValid && vif.pck.MWReady))
                            beats++;
                    end
                    @(negedge vif.clk);
                end
                RP_APB:
                begin
                    wait ((|vif.PSel && vif.PEnable) || (vif.CPSel && vif.CPEnable) || done);
                    if (it.addr[7:0] == 8'h40 && !done)
                    begin
                        if (vif.CPSel)
                            repeat (2) @(vif.cpck);
                        else
                            repeat (2) @(vif.apck);
                    end
                end
                default: wait (vif.apbq.size() != 0 || done);
            endcase
        endtask:wait_reset_point

        // Randomizes the item with the constraints that keep an overlapped read and write item pair legal.
        virtual function bit randomize_item ();
            return item.randomize() with
            {
                ovl_wr.rst == 1'b1;
                ovl_wr.write == 1'b1;
                ovl_wr.ovl == 1'b0;
                ovl -> (rst && !write && !bready_early && aw_delay == 0 && ovl_wr.aw_delay == 0 && ovl_wr.w_delay == 0);
                ovl -> (kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART} && ovl_wr.kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART});
                ovl -> ((kind == K_CLINT) == (ovl_wr.kind == K_CLINT));
                ovl -> (kind == K_CLINT || kind != ovl_wr.kind);
                ovl -> ((addr >> 3) != (ovl_wr.addr >> 3));
            };
        endfunction:randomize_item

        // Sends random accesses.
        virtual task body ();
            repeat (num_items)
            begin
                item = bus_item::type_id::create("item");
                if (!randomize_item())
                    `uvm_error(get_type_name(), "Item randomization failed")
                send(item);
            end
        endtask:body

    endclass:bus_vseq

    // Used by bus_test.
    class bus_directed_vseq extends bus_vseq;

        `uvm_object_utils(bus_directed_vseq)

        // Constructs the bus_directed_vseq.
        function new (string name = "bus_directed_vseq");
            super.new(name);
        endfunction:new

        // Builds an INCR item with random write data and every active byte lane strobed.
        function bus_item make (bit wr, bit [AW-1:0] a, int unsigned len, int unsigned sz);
            bus_item it;
            it = bus_item::type_id::create("it");
            it.rst = 1'b1;
            it.write = wr;
            it.addr = a;
            it.len = 8'(len);
            it.size = CACHE_AXI_SIZE'(sz);
            it.burst = INCR;
            it.rready_pct = 100;
            if (wr)
            begin
                for (int i = 0; i <= len; i++)
                begin
                    it.wdata.push_back(DW'({$urandom, $urandom}));
                    it.wstrb.push_back(lane_mask(it.beat_addr(i), it.size));
                end
            end
            return it;
        endfunction:make

        // Sends one access.
        task xfer (bit wr, bit [AW-1:0] a, int unsigned len, int unsigned sz);
            send(make(wr, a, len, sz));
        endtask:xfer

        // Writes a range and reads it back.
        task write_read (bit [AW-1:0] a, int unsigned len, int unsigned sz);
            xfer(1'b1, a, len, sz);
            xfer(1'b0, a, len, sz);
        endtask:write_read

        // Runs INCR bursts of 65, 128 and 256 beats on DRAM and boot ROM.
        task long_bursts ();
            int unsigned lens [] = '{64, 127, 255};
            foreach (lens[i])
            begin
                write_read(32'h8000_2000, lens[i], MAX_SIZE);
                write_read(32'h0000_1000, lens[i], MAX_SIZE);
            end
            `uvm_info("DIRECTED", "DIRECTED bus_long_burst", UVM_LOW)
        endtask:long_bursts

        // Runs INCR bursts from every unaligned start offset of every size, across a bus word boundary.
        task unaligned_incr ();
            int unsigned n = 0;
            bit [AW-1:0] base;
            bit [AW-1:0] a;
            for (int sz = 1; sz <= MAX_SIZE; sz++)
            begin
                for (int off = 1; off < (1 << sz); off++)
                begin
                    base = 32'h8000_3000 + AW'(64 * n);
                    a = base + AW'(DB - (1 << sz) + off);
                    n++;
                    xfer(1'b1, base, 7, MAX_SIZE);
                    write_read(a, 3, sz);
                    xfer(1'b0, base, 7, MAX_SIZE);
                    xfer(1'b0, 32'h0000_1000 + AW'(off), 3, sz);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_unaligned_incr", UVM_LOW)
        endtask:unaligned_incr

        // Runs single word and doubleword accesses at every unaligned offset of a device doubleword.
        task unaligned_dev ();
            bit [AW-1:0] devs [] = '{32'h0010_0000, 32'h0200_0000, 32'h0C00_0000, 32'h1000_0000};
            foreach (devs[d])
            begin
                xfer(1'b1, devs[d], 0, 2);
                xfer(1'b1, devs[d] + 4, 0, 2);
                for (int sz = 2; sz <= MAX_SIZE; sz++)
                    for (int off = 1; off < 8; off++)
                        write_read(devs[d] + AW'(off), 0, sz);
            end
            `uvm_info("DIRECTED", "DIRECTED bus_unaligned_dev", UVM_LOW)
        endtask:unaligned_dev

        // Writes bursts of several lengths and sizes with one-lane, empty and full strobes and reads them back.
        task wlast_strobes ();
            int unsigned beats [] = '{1, 2, 3, 4, 8, 16};
            bit [AW-1:0] base;
            bus_item it;
            for (int sz = 0; sz <= MAX_SIZE; sz++)
            begin
                base = 32'h8000_4000 + AW'(sz * 256);
                xfer(1'b1, base, 15, MAX_SIZE);
                foreach (beats[b])
                begin
                    it = make(1'b1, base, beats[b] - 1, sz);
                    foreach (it.wstrb[i])
                    begin
                        if (i % 3 == 0)
                            it.wstrb[i] = it.wstrb[i] & (~it.wstrb[i] + 1'b1);
                        else if (i % 3 == 1)
                            it.wstrb[i] = '0;
                    end
                    send(it);
                    xfer(1'b0, base, 15, MAX_SIZE);
                end
            end
            write_read(32'h0000_1000, 3, MAX_SIZE);
            `uvm_info("DIRECTED", "DIRECTED bus_wlast", UVM_LOW)
        endtask:wlast_strobes

        // Writes unmapped addresses next to every window and reads the neighbouring window words back.
        task unmapped_write ();
            bit [AW-1:0] near [] = '{32'h0000_1000, 32'h0000_1FF8, 32'h0010_0000, 32'h0010_0FF8, 32'h0200_0000,
                                     32'h0200_FFF8, 32'h0C00_0000, 32'h0FFF_FFF8, 32'h1000_0000, 32'h1000_00F8,
                                     32'h8000_0000, 32'h83FF_FFF8};
            bit [AW-1:0] holes [] = '{32'h0000_0FF8, 32'h0000_2000, 32'h000F_FFF8, 32'h0010_1000, 32'h01FF_FFF8,
                                      32'h0201_0000, 32'h0BFF_FFF8, 32'h1000_0100, 32'h1000_1000, 32'h7FFF_FFF8,
                                      32'h8400_0000, 32'hFFFF_FFF8};
            foreach (near[i])
                xfer(1'b1, near[i], 0, 2);
            foreach (holes[i])
                xfer(1'b1, holes[i], 0, MAX_SIZE);
            xfer(1'b1, 32'h8400_0000, 3, MAX_SIZE);
            foreach (near[i])
                xfer(1'b0, near[i], 0, 2);
            `uvm_info("DIRECTED", "DIRECTED bus_unmapped_write", UVM_LOW)
        endtask:unmapped_write

        // Runs wide, one-half, empty-strobe and burst accesses on every device, with PSLVERR on neither, either and both halves.
        task split_access ();
            bit [AW-1:0] devs [] = '{32'h0010_0000, 32'h0200_0000, 32'h0C00_0000, 32'h1000_0000};
            bit [AW-1:0] offs [] = '{32'h00, 32'h10, 32'h18, 32'h28};
            bit [DB-1:0] low = DB'((1 << (DB / 2)) - 1);
            bit [AW-1:0] a;
            bus_item it;
            foreach (devs[d])
            begin
                foreach (offs[o])
                begin
                    a = devs[d] + offs[o];
                    repeat(2) xfer(1'b1, a, 0, MAX_SIZE);
                    repeat(2) xfer(1'b0, a, 0, MAX_SIZE);
                    write_read(a, 0, 2);
                    write_read(a + 4, 0, 2);
                    it = make(1'b1, a, 0, MAX_SIZE);
                    it.wstrb[0] = low;
                    send(it);
                    it = make(1'b1, a, 0, MAX_SIZE);
                    it.wstrb[0] = ~low;
                    send(it);
                    for (int h = 0; h < 2; h++)
                    begin
                        it = make(1'b1, a + AW'(4 * h), 0, 2);
                        it.wstrb[0] = '0;
                        send(it);
                    end
                    xfer(1'b0, a, 0, MAX_SIZE);
                    write_read(a, 1, MAX_SIZE);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_split_access", UVM_LOW)
        endtask:split_access

        // Resets one access at a reset point, then rewrites and reads back the same range.
        task reset_one (bit wr, bit [AW-1:0] a, int unsigned len, int unsigned sz, bus_rst_point_t point);
            bus_item it;
            it = make(wr, a, len, sz);
            it.rst_point = point;
            it.rst_beat = 4;
            send(it);
            write_read(a, len, sz);
        endtask:reset_one

        // Resets during bursts to each target, during APB transfers and between the two halves of a split beat.
        task reset_in_flight ();
            bit [AW-1:0] bursts [] = '{32'h8000_5000, 32'h0000_1000, 32'h0200_0000, 32'h8400_0000};
            bit [AW-1:0] devs [] = '{32'h0010_0008, 32'h0200_0008, 32'h0C00_0008, 32'h1000_0008};
            for (int wr = 0; wr < 2; wr++)
            begin
                foreach (bursts[i])
                    reset_one(wr[0], bursts[i], 15, MAX_SIZE, RP_BEAT);
                foreach (devs[i])
                begin
                    reset_one(wr[0], devs[i], 0, 2, RP_APB);
                    reset_one(wr[0], devs[i] + AW'('h38), 0, 2, RP_APB);
                    if (DW == 64)
                        reset_one(wr[0], devs[i], 0, MAX_SIZE, RP_HALF);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_reset_in_flight", UVM_LOW)
        endtask:reset_in_flight

        // Offers a read and a single-beat or burst write in the same cycle on each device, then reads the written words.
        task overlapped_access ();
            bit [AW-1:0] devs [] = '{32'h0010_0020, 32'h0200_0020, 32'h0C00_0020, 32'h1000_0020};
            int unsigned lens [] = '{0, 3};
            bus_item it;
            foreach (devs[d])
            begin
                foreach (lens[i])
                begin
                    it = make(1'b0, devs[d], 0, 2);
                    it.ovl = 1'b1;
                    it.ovl_wr = make(1'b1, devs[d] + 8, lens[i], 2);
                    send(it);
                    xfer(1'b0, devs[d] + 8, 0, 2);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_overlap", UVM_LOW)
        endtask:overlapped_access

        // Reads the boot ROM with WRAP bursts of every length and size, from several starts inside the wrap container.
        task rom_wrap ();
            int unsigned lens [] = '{1, 3, 7, 15};
            int unsigned first [3];
            bus_item it;
            for (int sz = 0; sz <= MAX_SIZE; sz++)
            begin
                foreach (lens[i])
                begin
                    first = '{1, (lens[i] + 1) / 2, lens[i]};
                    foreach (first[j])
                    begin
                        it = make(1'b0, 32'h0000_1000 + AW'(first[j] << sz), lens[i], sz);
                        it.burst = WRAP;
                        send(it);
                    end
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_rom_wrap", UVM_LOW)
        endtask:rom_wrap

        // Sends a WRAP write burst of every length to DRAM, ROM, an APB device and the CLINT, then reads the wrap block back.
        task wrap_write ();
            bit [AW-1:0] tgts [] = '{32'h8000_8000, 32'h0000_1000, 32'h0010_0000, 32'h0200_0000};
            int unsigned lens [] = '{1, 3, 7, 15};
            bus_item it;
            foreach (tgts[t])
            begin
                foreach (lens[l])
                begin
                    it = make(1'b1, tgts[t] + AW'((lens[l] / 2 + 1) << 2), lens[l], 2);
                    it.burst = WRAP;
                    foreach (it.wstrb[i])
                        it.wstrb[i] = lane_mask(it.beat_addr(i), it.size);
                    send(it);
                    xfer(1'b0, tgts[t], lens[l], 2);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_wrap_write", UVM_LOW)
        endtask:wrap_write

        // Offers the data of a second write to another target before the response of the first, then reads both targets.
        task w_before_b ();
            bit [AW-1:0] tgts [] = '{32'h8000_6000, 32'h0000_1000, 32'h0010_0008, 32'h0200_0008, 32'h8400_0000};
            int unsigned lens [] = '{0, 3};
            bus_item it;
            bus_item nx;
            foreach (lens[l])
            begin
                foreach (tgts[i])
                begin
                    foreach (tgts[j])
                    begin
                        if (i != j)
                        begin
                            it = make(1'b1, tgts[i], lens[l], 2);
                            nx = make(1'b1, tgts[j], lens[l], 2);
                            it.b_delay = 6;
                            nx.aw_delay = 2;
                            nx.w_delay = 0;
                            it.next_wr = nx;
                            send(it);
                            xfer(1'b0, tgts[i], lens[l], 2);
                            xfer(1'b0, tgts[j], lens[l], 2);
                        end
                    end
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_w_before_b", UVM_LOW)
        endtask:w_before_b

        // Reads and writes every region with RREADY and BREADY held low until RVALID or BVALID is seen.
        task ready_after_valid ();
            bit [AW-1:0] tgts [] = '{32'h8000_7000, 32'h0000_1000, 32'h0010_0008, 32'h0200_0008, 32'h0C00_0004,
                                     32'h1000_0004, 32'h8400_0000};
            int unsigned lens [] = '{0, 3};
            bus_item it;
            foreach (lens[l])
            begin
                foreach (tgts[i])
                begin
                    for (int w = 1; w >= 0; w--)
                    begin
                        it = make(w[0], tgts[i], lens[l], 2);
                        it.ready_after_valid = 1'b1;
                        send(it);
                    end
                end
            end
            `uvm_info("DIRECTED", "DIRECTED bus_ready_after_valid", UVM_LOW)
        endtask:ready_after_valid

        // Runs every directed group.
        virtual task body ();
            long_bursts();
            unaligned_incr();
            unaligned_dev();
            wlast_strobes();
            unmapped_write();
            split_access();
            overlapped_access();
            reset_in_flight();
            rom_wrap();
            wrap_write();
            w_before_b();
            ready_after_valid();
        endtask:body

    endclass:bus_directed_vseq

endpackage:bus_seq_pkg

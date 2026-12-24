// Used by fetch_test_pkg.
package fetch_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import fetch_item_pkg::*;
    import fetch_code_pkg::IO_BASE;
    import fetch_code_pkg::LINE_BYTES;
    import rvc_ref_pkg::rvc_row_e;
    import rvc_ref_pkg::rvc_expand_row;
    import rvc_ref_pkg::R_COUNT;

    // Used by fetch_test_pkg.
    class fetch_seq extends base_seq #(fetch_item);

        `uvm_object_utils(fetch_seq)

        // Constructs the fetch_seq object with its name.
        function new (string name = "fetch_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:fetch_seq

    // Used by fetch_test_pkg.
    class fetch_directed_seq extends base_seq #(fetch_item);

        `uvm_object_utils(fetch_directed_seq)

        localparam logic [FINAL_DATA_WIDTH-1:0] BASE     = 'h2200;
        localparam logic [FINAL_DATA_WIDTH-1:0] RVC_BASE = 'h2400;
        localparam logic [FINAL_DATA_WIDTH-1:0] ERR_BASE = 'h2600;
        localparam logic [FINAL_DATA_WIDTH-1:0] VA       = 'h5200;
        localparam logic [31:0] NOP       = 32'h0000_0013;
        localparam logic [7:0]  NA4_NONE  = 8'h10;
        localparam logic [7:0]  NA4_X     = 8'h14;
        localparam logic [7:0]  TOR_X     = 8'h0c;
        localparam logic [7:0]  NAPOT_NONE = 8'h18;
        localparam logic [7:0]  NAPOT_X   = 8'h1c;
        localparam logic [7:0]  NAPOT_XWR = 8'h1f;
        localparam int          TIMEOUT   = 1000;

        virtual fetch_interface vif;
        int                     ways, stride;
        virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH, CACHE_AXI_SIZE) bus;
        virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH, CACHE_AXI_SIZE) wr;
        uvm_mem rom;

        priv_mode_t              mode;
        vm_mode_t                satp;
        bit                      sum_on, mxr_on;
        logic [7:0]              cfg   [PMP_ENTRIES];
        logic [PMP_ADDR_W-1:0]   paddr [PMP_ENTRIES];

        // Constructs the fetch_directed_seq object with its name.
        function new (string name = "fetch_directed_seq");
            super.new(name);
        endfunction:new

        // Selects M-mode, no translation and every PMP entry off.
        function void defaults ();
            mode   = MachineMode;
            satp   = Bare;
            sum_on = 1'b0;
            mxr_on = 1'b0;
            foreach (cfg[i])
            begin
                cfg[i]   = '0;
                paddr[i] = '0;
            end
        endfunction:defaults

        // Programs a PMP entry from a byte address and the NAPOT size bits.
        function void set_entry (int i, logic [7:0] c, logic [FINAL_DATA_WIDTH-1:0] at, logic [2:0] ones = 0);
            cfg[i]   = c;
            paddr[i] = PMP_ADDR_W'(at >> 2) | PMP_ADDR_W'(ones);
        endfunction:set_entry

        // Programs a PMP entry that covers the whole address space.
        function void set_all (int i, logic [7:0] c);
            cfg[i]   = c;
            paddr[i] = '1;
        endfunction:set_all

        // Sends one item at pc, optionally as a redirect that also flushes the ITLB.
        task drive (logic [FINAL_DATA_WIDTH-1:0] pc, bit redirect, bit stall = 0);
            item = fetch_item::type_id::create("item");
            start_item(item);
            item.rst             = 1'b1;
            item.PCF             = pc;
            item.Seq             = 1'b0;
            item.StallD          = stall;
            item.FlushD          = redirect;
            item.TLBFlush        = redirect;
            item.TLBFlushAnyVA   = 1'b1;
            item.TLBFlushAnyAsid = 1'b1;
            item.TLBFlushVPN     = '0;
            item.TLBFlushAsid    = '0;
            item.PrivMode        = mode;
            item.SatpMode        = satp;
            item.SatpAsid        = '0;
            item.MStatusSUM      = sum_on;
            item.MStatusMXR      = mxr_on;
            item.PmpCfg          = cfg;
            item.PmpAddr         = paddr;
            finish_item(item);
        endtask:drive

        // Holds pc until one unstalled, unflushed cycle of it is seen.
        task step (logic [FINAL_DATA_WIDTH-1:0] pc);
            for (int n = 0; n < TIMEOUT; n++)
            begin
                drive(pc, 1'b0);
                if (vif.pck.PCF === pc && vif.pck.StallD === 1'b0 && vif.pck.FlushD === 1'b0)
                    return;
            end
            `uvm_error("DIRECTED", $sformatf("fetch at %0h did not complete", pc))
        endtask:step

        // Redirects to pc and holds it until IF/ID holds its result.
        task fetch (logic [FINAL_DATA_WIDTH-1:0] pc);
            int taken;
            taken = 0;
            for (int n = 0; n < TIMEOUT && taken < 3; n++)
            begin
                drive(pc, 1'b1);
                if (vif.pck.FlushD === 1'b1)
                    taken++;
            end
            if (taken < 3)
                `uvm_error("DIRECTED", $sformatf("redirect to %0h was never taken", pc))
            repeat (3)
                step(pc);
        endtask:fetch

        // Fetches pc and compares the IF/ID fault fields with the specified outcome.
        task expect_fetch (logic [FINAL_DATA_WIDTH-1:0] pc, bit exc, exc_cause_t cause = InstrAccessFault, bit hi = 0);
            fetch(pc);
            if (vif.pck.ValidD !== 1'b1 || vif.pck.FetchExcD !== exc ||
                (exc && (vif.pck.FetchExcCauseD !== cause || vif.pck.FetchExcHiD !== hi)))
                `uvm_error("DIRECTED", $sformatf("pc %0h mode %s: expected fault %0d cause %s hi %0d, got valid %0d fault %0d cause %s hi %0d",
                           pc, mode.name(), exc, cause.name(), hi, vif.pck.ValidD, vif.pck.FetchExcD,
                           vif.pck.FetchExcCauseD.name(), vif.pck.FetchExcHiD))
        endtask:expect_fetch

        // Writes one halfword of the instruction memory through the backdoor.
        task put16 (logic [FINAL_DATA_WIDTH-1:0] at, logic [15:0] parcel);
            uvm_status_e   status;
            uvm_reg_data_t word;
            int unsigned   index, lane;
            index = at / (FINAL_DATA_WIDTH/8);
            lane  = (at % (FINAL_DATA_WIDTH/8)) / 2;
            rom.peek(status, index, word);
            word[16*lane +: 16] = parcel;
            rom.poke(status, index, word);
        endtask:put16

        // Writes one 32-bit word of the instruction memory through the backdoor.
        task put32 (logic [FINAL_DATA_WIDTH-1:0] at, logic [31:0] word);
            put16(at, word[15:0]);
            put16(at + 2, word[31:16]);
        endtask:put32

        // Pulses the I-cache invalidate input and waits for its acknowledge.
        task invalidate ();
            bit done;
            done = 1'b0;
            @(posedge vif.clk);
            vif.InvalidateAll <= 1'b1;
            for (int n = 0; n < TIMEOUT && !done; n++)
            begin
                @(negedge vif.clk);
                done = (vif.InvalidateDone === 1'b1);
                @(posedge vif.clk);
                vif.InvalidateAll <= 1'b0;
            end
            if (!done)
                `uvm_error("DIRECTED", "I-cache invalidate was not acknowledged")
        endtask:invalidate

        // Checks TOR, NA4, small NAPOT, entry priority and the no-match rule.
        task pmp_match ();
            defaults();
            mode = SupervisorMode;
            set_entry(0, '0, BASE);
            set_entry(1, TOR_X, BASE + 16);
            set_all(2, NAPOT_NONE);
            expect_fetch(BASE - 4, 1);
            expect_fetch(BASE, 0);
            expect_fetch(BASE + 12, 0);
            expect_fetch(BASE + 16, 1);
            defaults();
            mode = SupervisorMode;
            set_entry(0, TOR_X, BASE + 16);
            set_all(1, NAPOT_NONE);
            expect_fetch(BASE + 12, 0);
            expect_fetch(BASE + 16, 1);
            set_entry(0, NA4_X, BASE);
            expect_fetch(BASE - 4, 1);
            expect_fetch(BASE, 0);
            expect_fetch(BASE + 4, 1);
            set_entry(0, NAPOT_X, BASE);
            expect_fetch(BASE - 4, 1);
            expect_fetch(BASE, 0);
            expect_fetch(BASE + 4, 0);
            expect_fetch(BASE + 8, 1);
            set_entry(0, NAPOT_NONE, BASE);
            set_entry(1, NAPOT_X, BASE, 3'b111);
            expect_fetch(BASE, 1);
            expect_fetch(BASE + 8, 0);
            set_entry(0, NAPOT_X, BASE);
            set_entry(1, NAPOT_NONE, BASE, 3'b111);
            expect_fetch(BASE, 0);
            expect_fetch(BASE + 8, 1);
            defaults();
            set_entry(0, NA4_X, BASE + 'h40);
            expect_fetch(BASE, 0);
            mode = SupervisorMode;
            expect_fetch(BASE, 1);
            mode = UserMode;
            expect_fetch(BASE, 1);
        endtask:pmp_match

        // Straddles a PMP boundary with a 32-bit instruction and denies each half in turn.
        task pmp_partial ();
            logic [FINAL_DATA_WIDTH-1:0] edge_at;
            edge_at = BASE + 'h40;
            put16(edge_at - 2, NOP[15:0]);
            put16(edge_at, NOP[31:16]);
            invalidate();
            defaults();
            mode = SupervisorMode;
            set_all(0, NAPOT_XWR);
            expect_fetch(edge_at - 2, 0);
            set_entry(0, TOR_X, edge_at);
            set_all(1, NAPOT_NONE);
            expect_fetch(edge_at - 2, 1, InstrAccessFault, 1);
            set_entry(0, NA4_NONE, edge_at - 4);
            set_all(1, NAPOT_XWR);
            expect_fetch(edge_at - 2, 1, InstrAccessFault, 0);
        endtask:pmp_partial

        // Turns on translation in S-mode with the walker answering with the given 4 KiB leaf.
        task map_page (logic [6:0] flags);
            satp = Sv39;
            if (FINAL_DATA_WIDTH == 32)
                satp = Sv32;
            mode = SupervisorMode;
            vif.WalkForce <= 1'b1;
            vif.WalkPPN   <= MMU_PPN_W'(BASE >> 12);
            vif.WalkFlags <= flags;
        endtask:map_page

        // Denies the physical address, then the virtual address, of a translated fetch.
        task pmp_translated ();
            defaults();
            map_page(7'b0110101);
            set_entry(0, NA4_NONE, BASE);
            set_all(1, NAPOT_XWR);
            expect_fetch(VA, 1);
            set_entry(0, NA4_NONE, VA);
            expect_fetch(VA, 0);
            vif.WalkForce <= 1'b0;
        endtask:pmp_translated

        // Fetches from U and non-U pages with every SUM, MXR, X and mode value.
        task sum_mxr ();
            bit x, u, user, sum_bit, mxr_bit;
            for (int c = 0; c < 32; c++)
            begin
                {x, u, user, sum_bit, mxr_bit} = 5'(c);
                defaults();
                set_all(0, NAPOT_XWR);
                map_page({1'b0, 1'b1, 1'b1, u, x, 1'b0, 1'b1});
                if (user)
                    mode = UserMode;
                sum_on = sum_bit;
                mxr_on = mxr_bit;
                expect_fetch(VA, !x || (u != user), InstrPageFault);
            end
            vif.WalkForce <= 1'b0;
        endtask:sum_mxr

        // Fetches from the peripheral window and checks that no AXI read is issued.
        task pma ();
            int reads;
            reads = 0;
            defaults();
            set_all(0, NAPOT_XWR);
            invalidate();
            fetch(BASE);
            fork
                begin
                    fork
                        forever
                        begin
                            @(posedge bus.clk);
                            if (bus.MARValid && bus.MARReady)
                                reads++;
                        end
                    join_none
                    expect_fetch(FINAL_DATA_WIDTH'(IO_BASE) + BASE, 1);
                    mode = SupervisorMode;
                    expect_fetch(FINAL_DATA_WIDTH'(IO_BASE) + BASE + 4, 1);
                    disable fork;
                end
            join
            if (reads != 0)
                `uvm_error("DIRECTED", $sformatf("%0d AXI reads for a peripheral fetch", reads))
        endtask:pma

        // Changes a cached word, invalidates the I-cache and checks that the new word is fetched.
        task fencei ();
            logic [31:0] words [2];
            words = '{32'h0010_0093, 32'h0020_0093};
            defaults();
            foreach (words[i])
            begin
                put32(BASE + 'h60, words[i]);
                invalidate();
                expect_fetch(BASE + 'h60, 0);
                if (vif.pck.InstructionD !== words[i])
                    `uvm_error("DIRECTED", $sformatf("after invalidate expected %0h, got %0h", words[i], vif.pck.InstructionD))
            end
        endtask:fencei

        // Places one parcel of every compressed listing row in memory and fetches each.
        task rvc_forms ();
            bit          seen [R_COUNT];
            logic [15:0] forms [$];
            rvc_row_e    row;
            for (int p = 0; p < 65536; p++)
            begin
                if (p[1:0] != 2'b11)
                begin
                    void'(rvc_expand_row(16'(p), FINAL_DATA_WIDTH, row));
                    if (!seen[row])
                    begin
                        seen[row] = 1'b1;
                        forms.push_back(16'(p));
                    end
                end
            end
            foreach (forms[i])
                put16(RVC_BASE + 2 * i, forms[i]);
            invalidate();
            defaults();
            fetch(RVC_BASE);
            foreach (forms[i])
                step(RVC_BASE + 2 * i);
        endtask:rvc_forms

        // Fails the refill beats from lo to hi, or none when lo is above hi.
        task fail_reads (logic [FINAL_ADDR_WIDTH-1:0] lo = '1, logic [FINAL_ADDR_WIDTH-1:0] hi = '0);
            invalidate();
            vif.ErrLo   <= lo;
            vif.ErrHi   <= hi;
            vif.RespErr <= (lo <= hi);
        endtask:fail_reads

        // Fails a whole refill and checks for a single read and an instruction access fault.
        task refill_error ();
            int reads;
            bit faulted;
            reads   = 0;
            faulted = 1'b0;
            fetch(BASE);
            invalidate();
            fetch(BASE);
            vif.RespErr <= 1'b1;
            fork
                begin
                    fork
                        while (!faulted)
                        begin
                            @(posedge bus.clk);
                            if (bus.MARValid && bus.MARReady)
                                reads++;
                            @(negedge bus.clk);
                            faulted = (vif.ValidD === 1'b1) && (vif.FetchExcD === 1'b1);
                        end
                    join_none
                    for (int n = 0; n < TIMEOUT && !faulted; n++)
                        drive(ERR_BASE, vif.pck.PCF !== ERR_BASE);
                    disable fork;
                end
            join
            vif.RespErr <= 1'b0;
            if (!faulted || vif.FetchExcCauseD !== InstrAccessFault)
                `uvm_error("DIRECTED", $sformatf("no instruction access fault within %0d cycles of a failed refill", TIMEOUT))
            if (reads != 1)
                `uvm_error("DIRECTED", $sformatf("failed refill issued %0d reads, expected 1", reads))
            expect_fetch(ERR_BASE, 0);
        endtask:refill_error

        // Fails single beats: a later beat that replaces a valid line, and each half of an instruction that crosses a line.
        task refill_error_beat ();
            logic [FINAL_DATA_WIDTH-1:0] other, edge_at;
            other   = ERR_BASE + ways * stride;
            edge_at = ERR_BASE + LINE_BYTES;
            for (int w = 0; w < LINE_BYTES / 4; w++)
            begin
                for (int k = 0; k <= ways; k++)
                    put32(ERR_BASE + k * stride + 4 * w, NOP | ((16 * k + w + 1) << 20));
            end
            fail_reads(FINAL_ADDR_WIDTH'(other + LINE_BYTES - 4), FINAL_ADDR_WIDTH'(other + LINE_BYTES - 1));
            for (int k = 0; k < ways; k++)
                expect_fetch(ERR_BASE + k * stride, 0);
            expect_fetch(other, 0);
            for (int w = 0; w < ways * LINE_BYTES / 4; w++)
            begin
                expect_fetch(ERR_BASE + (w / (LINE_BYTES / 4)) * stride + 4 * (w % (LINE_BYTES / 4)), 0);
                if (vif.pck.InstructionD !== (NOP | ((16 * (w / (LINE_BYTES / 4)) + (w % (LINE_BYTES / 4)) + 1) << 20)))
                    `uvm_error("DIRECTED", $sformatf("word %0d of the replaced line is %0h after a failed refill", w, vif.pck.InstructionD))
            end
            expect_fetch(other + LINE_BYTES - 4, 1);
            put16(edge_at - 2, NOP[15:0]);
            put16(edge_at, NOP[31:16]);
            fail_reads(FINAL_ADDR_WIDTH'(edge_at), FINAL_ADDR_WIDTH'(edge_at + 3));
            expect_fetch(edge_at - 2, 1, InstrAccessFault, 1);
            fail_reads(FINAL_ADDR_WIDTH'(edge_at - 4), FINAL_ADDR_WIDTH'(edge_at - 1));
            expect_fetch(edge_at - 2, 1, InstrAccessFault, 0);
            fail_reads();
            expect_fetch(edge_at - 2, 0);
        endtask:refill_error_beat

        // Stalls the decode stage across a failed refill: the requested word fails, or only the last or first word of its line fails.
        task refill_error_stall ();
            int reads;
            logic [FINAL_DATA_WIDTH-1:0] pc, last;
            last = ERR_BASE + LINE_BYTES - 4;
            for (int k = 0; k < 3; k++)
            begin
                reads = 0;
                pc    = ERR_BASE;
                fetch(BASE);
                // Selects the failing words and the requested word.
                case (k)
                    0:       fail_reads(FINAL_ADDR_WIDTH'(ERR_BASE), FINAL_ADDR_WIDTH'(last + 3));
                    1:       fail_reads(FINAL_ADDR_WIDTH'(last), FINAL_ADDR_WIDTH'(last + 3));
                    default:
                    begin
                        fail_reads(FINAL_ADDR_WIDTH'(ERR_BASE), FINAL_ADDR_WIDTH'(ERR_BASE + 3));
                        pc = last;
                    end
                endcase
                for (int n = 0; n < TIMEOUT && vif.pck.PCF !== pc; n++)
                    drive(pc, 1'b1);
                fork
                    begin
                        fork
                            forever
                            begin
                                @(posedge bus.clk);
                                if (bus.MARValid && bus.MARReady)
                                    reads++;
                            end
                        join_none
                        repeat (60)
                            drive(pc, 1'b0, 1'b1);
                        disable fork;
                    end
                join
                if (reads > 1)
                    `uvm_error("DIRECTED", $sformatf("failed refill %0d issued %0d reads during a stall, expected 1", k, reads))
                step(pc);
                drive(pc, 1'b0, 1'b1);
                if (vif.pck.ValidD !== 1'b1 || vif.pck.FetchExcD !== (k == 0) || (k == 0 && vif.pck.FetchExcCauseD !== InstrAccessFault))
                    `uvm_error("DIRECTED", $sformatf("wrong fetch fault after stalled failed refill %0d", k))
                fail_reads();
                expect_fetch(pc, 0);
            end
        endtask:refill_error_stall

        // Checks that no read is issued while FENCE.I holds the fetch.
        task fence_hold ();
            int reads;
            reads = 0;
            defaults();
            drive(BASE, 1'b0, 1'b1);
            @(negedge vif.clk);
            vif.FenceIM <= 1'b1;
            invalidate();
            fork
                begin
                    fork
                        forever
                        begin
                            @(posedge bus.clk);
                            if (bus.MARValid && bus.MARReady)
                                reads++;
                        end
                    join_none
                    repeat (20)
                        drive(BASE, 1'b0, 1'b1);
                    disable fork;
                end
            join
            @(negedge vif.clk);
            vif.FenceIM <= 1'b0;
            if (reads != 0)
                `uvm_error("DIRECTED", $sformatf("%0d reads issued while FENCE.I held the fetch", reads))
            expect_fetch(BASE, 0);
        endtask:fence_hold

        // Flushes and stalls in the same cycle and checks that IF/ID holds a bubble.
        task flush_under_stall (logic [FINAL_DATA_WIDTH-1:0] pc);
            @(negedge vif.clk);
            vif.FlushUnderStall <= 1'b1;
            repeat (3)
                drive(pc, 1'b1, 1'b1);
            @(negedge vif.clk);
            vif.FlushUnderStall <= 1'b0;
            if (vif.pck.ValidD !== 1'b0 || vif.pck.InstructionD !== NOP || vif.pck.FetchExcD !== 1'b0)
                `uvm_error("DIRECTED", $sformatf("flush under stall at %0h: valid %0d instruction %0h fault %0d", pc,
                           vif.pck.ValidD, vif.pck.InstructionD, vif.pck.FetchExcD))
        endtask:flush_under_stall

        // Flushes a stalled cache hit and a stalled, held refill error.
        task stall_flush ();
            defaults();
            set_all(0, NAPOT_XWR);
            expect_fetch(BASE, 0);
            repeat (3)
                drive(BASE, 1'b0, 1'b1);
            flush_under_stall(BASE);
            expect_fetch(BASE, 0);
            fail_reads(FINAL_ADDR_WIDTH'(ERR_BASE), FINAL_ADDR_WIDTH'(ERR_BASE + LINE_BYTES - 1));
            fetch(BASE);
            for (int n = 0; n < TIMEOUT && vif.pck.PCF !== ERR_BASE; n++)
                drive(ERR_BASE, 1'b1);
            repeat (60)
                drive(ERR_BASE, 1'b0, 1'b1);
            flush_under_stall(ERR_BASE);
            fail_reads();
            expect_fetch(ERR_BASE, 0);
        endtask:stall_flush

        // Waits for the value of a write-channel handshake to be seen at a clock edge.
        task wr_wait (ref logic flag);
            for (int n = 0; n < TIMEOUT; n++)
            begin
                @(negedge wr.clk);
                if (flag === 1'b1)
                begin
                    @(posedge wr.clk);
                    return;
                end
            end
            `uvm_error("DIRECTED", "instruction memory handshake timed out")
        endtask:wr_wait

        // Reads a two-beat burst from address 0 with a stalled first beat and a second address pending.
        task rom_read (axi_burst_t burst, output logic [FINAL_DATA_WIDTH-1:0] data [2]);
            wr.MARAddr  <= '0;
            wr.MARLen   <= 8'd1;
            wr.MARSize  <= CACHE_AXI_SIZE'($clog2(FINAL_DATA_WIDTH/8));
            wr.MARBurst <= burst;
            wr.MARValid <= 1'b1;
            wr.MRReady  <= 1'b0;
            wr_wait(wr.MARReady);
            repeat (2)
                @(posedge wr.clk);
            wr.MARValid <= 1'b0;
            wr.MRReady  <= 1'b1;
            foreach (data[i])
            begin
                wr_wait(wr.MRRValid);
                data[i] = wr.MRRData;
            end
            wr.MRReady <= 1'b0;
        endtask:rom_read

        // Sends one write data beat.
        task rom_beat (bit last);
            wr.MWValid <= 1'b1;
            wr.MWLast  <= last;
            wr_wait(wr.MWReady);
            wr.MWValid <= 1'b0;
        endtask:rom_beat

        // Holds the write response for two cycles, checks that it is SLVERR and accepts it.
        task rom_response ();
            repeat (3)
                @(negedge wr.clk);
            if (wr.MBValid !== 1'b1 || wr.MBResp !== AXI_SLVERR || wr.MAWReady !== 1'b0)
                `uvm_error("DIRECTED", $sformatf("write response valid %0d resp %s awready %0d", wr.MBValid, wr.MBResp.name(), wr.MAWReady))
            wr.MBReady <= 1'b1;
            @(posedge wr.clk);
            wr.MBReady <= 1'b0;
        endtask:rom_response

        // Checks that the read-only instruction memory answers writes with SLVERR and keeps its contents.
        task rom_write ();
            logic [FINAL_DATA_WIDTH-1:0] prior [2], later [2], fixed_data [2];
            rom_read(INCR, prior);
            wr.MWValid  <= 1'b1;
            wr.MWLast   <= 1'b0;
            wr.MWData   <= ~prior[0];
            wr.MWStrb   <= '1;
            @(posedge wr.clk);
            wr.MAWAddr  <= '0;
            wr.MAWLen   <= 8'd1;
            wr.MAWSize  <= CACHE_AXI_SIZE'($clog2(FINAL_DATA_WIDTH/8));
            wr.MAWBurst <= INCR;
            wr.MAWValid <= 1'b1;
            wr_wait(wr.MAWReady);
            wr.MAWLen <= 8'd0;
            wr_wait(wr.MWReady);
            wr.MWValid <= 1'b0;
            repeat (2)
                @(posedge wr.clk);
            rom_beat(1'b1);
            rom_response();
            wr_wait(wr.MAWReady);
            wr.MAWValid <= 1'b0;
            rom_beat(1'b1);
            rom_response();
            wr.MAWValid <= 1'b1;
            wr_wait(wr.MAWReady);
            wr.MAWValid <= 1'b0;
            rom_beat(1'b0);
            rom_response();
            rom_read(INCR, later);
            rom_read(FIXED, fixed_data);
            if (later != prior || fixed_data[0] !== prior[0] || fixed_data[1] !== prior[0])
                `uvm_error("DIRECTED", $sformatf("instruction memory read %p then %p, fixed burst %p", prior, later, fixed_data))
        endtask:rom_write

        // Runs every directed group after filling the test region with NOPs.
        virtual task body ();
            ways   = vif.CacheWays;
            stride = (CACHE_TOTAL_LINES / ways) * LINE_BYTES;
            defaults();
            fetch(BASE);
            for (int off = 0; off < 'h90; off += 4)
                put32(BASE - 16 + off, NOP);
            invalidate();
            pmp_match();
            `uvm_info("DIRECTED", "DIRECTED fetch_pmp_match", UVM_LOW)
            pmp_partial();
            `uvm_info("DIRECTED", "DIRECTED fetch_pmp_partial", UVM_LOW)
            pmp_translated();
            `uvm_info("DIRECTED", "DIRECTED fetch_pmp_translated", UVM_LOW)
            sum_mxr();
            `uvm_info("DIRECTED", "DIRECTED fetch_sum_mxr", UVM_LOW)
            pma();
            `uvm_info("DIRECTED", "DIRECTED fetch_pma", UVM_LOW)
            fencei();
            fence_hold();
            `uvm_info("DIRECTED", "DIRECTED fetch_fencei", UVM_LOW)
            rom_write();
            `uvm_info("DIRECTED", "DIRECTED fetch_rom_write", UVM_LOW)
            rvc_forms();
            `uvm_info("DIRECTED", "DIRECTED fetch_rvc_forms", UVM_LOW)
            defaults();
            set_all(0, NAPOT_XWR);
            refill_error();
            refill_error_beat();
            refill_error_stall();
            `uvm_info("DIRECTED", "DIRECTED fetch_refill_error", UVM_LOW)
            stall_flush();
            `uvm_info("DIRECTED", "DIRECTED fetch_stall_flush", UVM_LOW)
        endtask:body

    endclass:fetch_directed_seq

endpackage:fetch_seq_pkg

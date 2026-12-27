// Used by ddr5_env_pkg.
package ddr5_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import axi_item_pkg::*;
    import ddr5_tb_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_mem_pkg::*;
    import ddr5_reg_pkg::*;

    localparam int REF_EARLY = 8;
    localparam int REF_LATE  = 150;
    localparam longint WRITE_CLOCKS = 12;

    // Used by ddr5_env: compares responses, data and registers, and the commands against the queue order and the block rules.
    class ddr5_scoreboard extends base_scoreboard #(ddr5_item);

        `uvm_component_utils(ddr5_scoreboard)

        // Constructs the scoreboard.
        function new (string name = "ddr5_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        ddr5_reg_model regs;
        ddr5_mem       mem;

        ddr5_item      act_w [$];
        ddr5_item      exp_w [$];
        ddr5_item      cmd_w [$];
        ddr5_item      recent_w [$];
        bit [25:0]     act_r [$];
        bit [25:0]     exp_r [$];
        bit [25:0]     last_r;
        bit            have_r;

        bit            open [16];
        bit [15:0]     open_row [16];
        longint        t_act [int unsigned];
        longint        t_rd [int unsigned];
        longint        t_wr [int unsigned];
        longint        t_wr_bg [int unsigned];
        longint        t_ref = -1;
        longint        t_mrw = -1;
        longint        t_start = -1;
        longint        t_latch = -1;
        longint        t_dll = -1;
        longint        next_due = -1;
        longint        period;
        bit            uncertain;
        int unsigned   mpc_n;
        bit [8:0]      mrw_seen;
        bit [1:0]      trained;
        bit [3:0]      last_state;

        // Counts one comparison and reports a mismatch.
        function void expect_that (bit ok, string what);
            if (ok)
                success++;
            else
            begin
                fail++;
                `uvm_error(get_type_name(), what)
            end
        endfunction:expect_that

        // Checks that a distance in controller clocks is at least the programmed register value.
        function void gap (longint from, longint cyc, bit [11:0] r, string what);
            if (from >= 0)
                expect_that(cyc - from >= longint'(regs.val[r]), $sformatf("%s after %0d clocks, programmed %0d", what, cyc - from, regs.val[r]));
        endfunction:gap

        // Takes the observed and the expected items as they arrive.
        virtual task run_phase (uvm_phase phase);
            ddr5_item act;
            ddr5_item exp;
            fork
                forever
                begin
                    actual_fifo.get(act);
                    observed(act);
                end
                forever
                begin
                    expected_fifo.get(exp);
                    expected(exp);
                end
            join
        endtask:run_phase

        // Handles one item of the command and data port.
        function void observed (ddr5_item t);
            // Selects the kind of the observed event.
            case (t.kind)
                DI_RESET: on_reset();
                DI_CMD:   command(t);
                DI_WORDS: words(t);
                default:  training(t);
            endcase
        endfunction:observed

        // Handles one predicted item.
        function void expected (ddr5_item t);
            // Selects the kind of the expectation.
            case (t.kind)
                DI_REG:   register_access(t);
                DI_BRESP: write_response(t);
                DI_READ:  read_data(t);
                DI_WBLOCK:
                begin
                    exp_w.push_back(t);
                    match_writes();
                end
                default:
                begin
                    exp_r.push_back(t.block);
                    match_reads();
                end
            endcase
        endfunction:expected

        // Drops everything in flight; the bytes of writes that the device may not hold are forgotten.
        function void on_reset ();
            foreach (exp_w[i])
            begin
                mem.forget_block(exp_w[i].block, exp_w[i].mask);
            end
            foreach (cmd_w[i])
            begin
                mem.forget_block(cmd_w[i].block, '1);
            end
            foreach (recent_w[i])
            begin
                if (ddr5_cycle() - recent_w[i].cyc < WRITE_CLOCKS)
                    mem.forget_block(recent_w[i].block, '1);
            end
            recent_w.delete();
            act_w.delete();
            exp_w.delete();
            cmd_w.delete();
            act_r.delete();
            exp_r.delete();
            have_r = 0;
            foreach (open[i])
            begin
                open[i] = 0;
            end
            t_act.delete();
            t_rd.delete();
            t_wr.delete();
            t_wr_bg.delete();
            t_ref = -1;
            t_mrw = -1;
            t_start = -1;
            t_latch = -1;
            t_dll = -1;
            next_due = -1;
            uncertain = 0;
            mpc_n = 0;
            mrw_seen = '0;
            trained = '0;
            last_state = '0;
        endfunction:on_reset

        // Checks one device command: banks, programmed distances, queue order and the values of the initialization.
        function void command (ddr5_item t);
            int unsigned b;
            b = {t.bg, t.ba};
            if (t.cmd != DDR5_MPC || t.op != 8'h04)
                gap(t_latch, t.cyc, R_TZQLAT, "command after ZQ latch");
            if (t.cmd != DDR5_MRW)
                gap(t_mrw, t.cyc, R_TMRD, "command after MRW");
            // Selects the checks of the command.
            case (t.cmd)
                DDR5_ACT:
                begin
                    expect_that(!open[b], "ACT to an open bank");
                    open[b] = 1;
                    open_row[b] = t.row;
                    gap(t_act.exists(b) ? t_act[b] : -1, t.cyc, R_TRC, "ACT to ACT");
                    gap(t_rd.exists(b) ? t_rd[b] : -1, t.cyc, R_TRDA, "READ to ACT");
                    gap(t_wr.exists(b) ? t_wr[b] : -1, t.cyc, R_TWRA, "WRITE to ACT");
                    gap(t_ref, t.cyc, R_TRFC1, "ACT after REFab");
                    if (next_due >= 0 && !uncertain)
                        expect_that(t.cyc <= next_due + REF_EARLY, "ACT while a refresh is due");
                    t_act[b] = t.cyc;
                end
                DDR5_RD, DDR5_WR: column(t, b);
                DDR5_REF:         refresh(t);
                DDR5_MRW:         mode_write(t);
                DDR5_MPC:         mpc(t);
                default:          expect_that(0, "illegal command");
            endcase
        endfunction:command

        // Checks a READ or WRITE and matches it with the head of the request queue.
        function void column (ddr5_item t, int unsigned b);
            ddr5_push_t p;
            expect_that(open[b], "READ or WRITE without its own ACT");
            expect_that(t.ap, "READ or WRITE without auto-precharge");
            open[b] = 0;
            t.block = {open_row[b], t.ba, t.col, t.bg};
            gap(t_act.exists(b) ? t_act[b] : -1, t.cyc, R_TRCD, "ACT to column command");
            gap(t_dll, t.cyc, R_TDLLK, "column command after DLL reset");
            if (ddr5_pushed.size() == 0)
                expect_that(0, "command without a queued request");
            else
            begin
                p = ddr5_pushed.pop_front();
                expect_that(p.write == (t.cmd == DDR5_WR) && p.block == t.block,
                      $sformatf("command %s block %0h, queue head write=%0d block %0h", t.cmd.name(), t.block, p.write, p.block));
            end
            if (t.cmd == DDR5_WR)
            begin
                t_wr[b] = t.cyc;
                t_wr_bg[t.bg] = t.cyc;
                cmd_w.push_back(t);
                recent_w.push_back(t);
                if (recent_w.size() > 4)
                    void'(recent_w.pop_front());
            end
            else
            begin
                foreach (t_wr_bg[g])
                begin
                    gap(t_wr_bg[g], t.cyc, g == int'(t.bg) ? R_TWTRL : R_TWTRS, "WRITE to READ");
                end
                t_rd[b] = t.cyc;
                act_r.push_back(t.block);
                match_reads();
            end
        endfunction:column

        // Checks that each REFab comes in the interval after its own became due.
        function void refresh (ddr5_item t);
            gap(t_ref, t.cyc, R_TRFC1, "REFab after REFab");
            t_ref = t.cyc;
            if (next_due < 0)
            begin
                period = current_period();
                next_due = t.cyc + period;
                return;
            end
            if (uncertain)
                return;
            if (t.cyc < next_due - REF_EARLY)
                expect_that(0, $sformatf("REFab %0d clocks before its interval ends", next_due - t.cyc));
            else
            begin
                expect_that(t.cyc <= next_due + REF_LATE, $sformatf("REFab %0d clocks after its interval ended", t.cyc - next_due));
                next_due += period;
            end
        endfunction:refresh

        // Returns the refresh interval that the registers select.
        function longint current_period ();
            return longint'(regs.val[R_TREFI]) * (regs.val[R_REFRESH][0] ? 2 : 1);
        endfunction:current_period

        // Moves the end of the running interval at a rate change; a change next to the end is not judged.
        function void rate_change (longint cyc);
            longint fresh;
            fresh = current_period();
            if (next_due >= 0 && fresh != period)
            begin
                if (cyc >= next_due - 2 * REF_EARLY && cyc <= next_due + 2 * REF_EARLY)
                    uncertain = 1;
                else if (cyc < next_due)
                begin
                    next_due = next_due - period + fresh;
                    if (next_due < cyc)
                        next_due = cyc;
                end
            end
            period = fresh;
        endfunction:rate_change

        // Checks the address and value of a mode register write.
        function void mode_write (ddr5_item t);
            bit ok;
            // Selects the value that the initialization writes to the register.
            case (t.mra)
                8'd0:    ok = (t.op == 8'h08);
                8'd4:    ok = (t.op == 8'h00);
                8'd5:    ok = (t.op == 8'h20);
                8'd6:    ok = (t.op == 8'h00);
                8'd8:    ok = (t.op == 8'h08);
                default: ok = 0;
            endcase
            expect_that(ok, $sformatf("MRW MR%0d value %0h", t.mra, t.op));
            if (ok)
            begin
                expect_that(!mrw_seen[t.mra[3:0]], "mode register written twice");
                mrw_seen[t.mra[3:0]] = 1'b1;
            end
            gap(t_mrw, t.cyc, R_TMRW, "MRW after MRW");
            t_mrw = t.cyc;
        endfunction:mode_write

        // Checks the order and operands of the four MPC.
        function void mpc (ddr5_item t);
            bit [7:0] want;
            // Selects the operand of the next MPC of the sequence.
            case (mpc_n)
                0:       want = 8'h80;
                1:       want = 8'h02;
                2:       want = 8'h05;
                default: want = 8'h04;
            endcase
            expect_that(mpc_n < 4 && t.op == want, $sformatf("MPC number %0d operand %0h", mpc_n, t.op));
            mpc_n++;
            if (t.op == 8'h02)
                t_dll = t.cyc;
            if (t.op == 8'h05)
                t_start = t.cyc;
            if (t.op == 8'h04)
            begin
                gap(t_start, t.cyc, R_TZQCAL, "ZQ latch after ZQ start");
                t_latch = t.cyc;
            end
        endfunction:mpc

        // Attaches the two write words to their WRITE and checks their clocks.
        function void words (ddr5_item t);
            ddr5_item c;
            if (cmd_w.size() == 0)
            begin
                expect_that(0, "write words without a WRITE");
                return;
            end
            c = cmd_w.pop_front();
            expect_that(t.cyc == c.cyc + 5 && t.cyc2 == c.cyc + 6, $sformatf("write words %0d and %0d clocks after WRITE", t.cyc - c.cyc, t.cyc2 - c.cyc));
            c.data = t.data;
            c.mask = t.mask;
            act_w.push_back(c);
            match_writes();
        endfunction:words

        // Compares each WRITE with the next expected block: address, mask, WR_P and the written bytes.
        function void match_writes ();
            ddr5_item a;
            ddr5_item e;
            bit ok;
            while (act_w.size() != 0 && exp_w.size() != 0)
            begin
                a = act_w.pop_front();
                e = exp_w.pop_front();
                ok = (a.block == e.block) && (a.mask == e.mask) && (a.wr_p == (e.mask == '1));
                for (int i = 0; i < 32; i++)
                begin
                    if (e.mask[i] && a.data[8*i +: 8] != e.data[8*i +: 8])
                        ok = 0;
                end
                expect_that(ok, $sformatf("WRITE block %0h mask %0h wr_p %0d data %0h, expected block %0h mask %0h data %0h",
                                    a.block, a.mask, a.wr_p, a.data, e.block, e.mask, e.data));
            end
        endfunction:match_writes

        // Compares the READ addresses with the expected blocks; a repeated READ of the last block is permitted.
        function void match_reads ();
            bit [25:0] a;
            while (act_r.size() != 0 && exp_r.size() != 0)
            begin
                if (act_r[0] == exp_r[0])
                begin
                    last_r = act_r.pop_front();
                    have_r = 1;
                    void'(exp_r.pop_front());
                    success++;
                end
                else if (have_r && act_r[0] == last_r)
                    void'(act_r.pop_front());
                else
                begin
                    a = act_r.pop_front();
                    expect_that(0, $sformatf("READ block %0h, expected %0h", a, exp_r.pop_front()));
                end
            end
        endfunction:match_reads

        // Checks the training handshake order and that the DLL is locked before stage 2.
        function void training (ddr5_item t);
            if (t.train_req && t.train_done && !trained[t.train_stage])
                trained[t.train_stage] = 1'b1;
            else if (t.train_req && !t.train_done)
            begin
                expect_that(!trained[t.train_stage], "training stage requested twice");
                if (t.train_stage)
                begin
                    expect_that(trained[0], "stage 2 before stage 1");
                    gap(t_dll, t.cyc, R_TDLLK, "training stage 2 after DLL reset");
                    gap(t_mrw, t.cyc, R_TMRD, "training stage 2 after MRW");
                end
            end
        endfunction:training

        // Compares one register transfer: no wait state, error response, data and the status rules.
        function void register_access (ddr5_item t);
            bit [11:0] a;
            bit [31:0] d;
            a = t.apb.PAddr[11:0];
            d = t.apb.PRData;
            expect_that(t.apb.Waits == 0, "PREADY was low");
            expect_that(t.apb.PSlvErr === t.exp_err, $sformatf("PSLVERR %0d at %0h, expected %0d", t.apb.PSlvErr, a, t.exp_err));
            if (t.apb.PWrite)
            begin
                if (!t.exp_err && (a == R_REFRESH || a == R_TREFI))
                    rate_change(t.cyc);
                return;
            end
            if (a != R_STATUS || t.exp_err)
            begin
                expect_that(d === t.exp_data, $sformatf("register %0h reads %0h, expected %0h", a, d, t.exp_data));
                return;
            end
            expect_that((d & ~32'hF1) == 0 && d[7:4] <= 11 && d[0] == (d[7:4] == 11), $sformatf("STATUS %0h", d));
            expect_that(d[7:4] >= last_state, $sformatf("state code %0d after %0d", d[7:4], last_state));
            if (!regs.started())
                expect_that(d == 0, "STATUS not zero before Start");
            last_state = d[7:4];
            if (d[0])
                expect_that(t_ref >= 0 && trained == 2'b11 && mrw_seen == 9'h171 && mpc_n == 4, "Ready before the initialization ended");
        endfunction:register_access

        // Compares the response, ID and beat count of a write and that its blocks were queued before BVALID.
        function void write_response (ddr5_item t);
            axi_item x;
            x = t.axi;
            expect_that(2'(x.resp[0]) == t.exp_resp, $sformatf("BRESP %s: %s", x.resp[0].name(), x.convert2str()));
            expect_that(x.rsp_id[0] == x.id, $sformatf("BID %0h for AWID %0h", x.rsp_id[0], x.id));
            expect_that(x.has_last && x.wdata.size() == x.len + 1, "BVALID before the last write beat");
            expect_that(t.pushed >= t.blocks, $sformatf("BVALID with %0d of %0d write requests queued", t.pushed, t.blocks));
        endfunction:write_response

        // Compares every beat of a read: count, RLAST, response, ID and data.
        function void read_data (ddr5_item t);
            axi_item x;
            int unsigned key;
            x = t.axi;
            expect_that(x.rdata.size() == x.len + 1 && x.rlast_beats == x.len + 1, $sformatf("read beats %0d, RLAST at %0d: %s", x.rdata.size(), x.rlast_beats, x.convert2str()));
            foreach (x.rdata[n])
            begin
                expect_that(2'(x.resp[n]) == t.exp_resp && x.rsp_id[n] == x.id,
                      $sformatf("beat %0d RRESP %s RID %0h: addr=%0h id=%0h", n, x.resp[n].name(), x.rsp_id[n], x.addr, x.id));
                if (t.exp_resp != 0)
                    expect_that(x.rdata[n] == 0, "refused read returns data");
                for (int l = 0; l < AXI_DB; l++)
                begin
                    key = n * 32 + l;
                    if (t.ok_vals.exists(key))
                        expect_that(t.ok_vals[key][x.rdata[n][8*l +: 8]], $sformatf("read data %0h at beat %0d lane %0d: addr=%0h len=%0d size=%0d burst=%0d",
                                                                              x.rdata[n][8*l +: 8], n, l, x.addr, x.len, x.size, x.burst));
                end
            end
        endfunction:read_data

        // Fails when commands, blocks or words are left over, when a refresh is missing or when nothing was compared.
        virtual function void check_phase (uvm_phase phase);
            super.check_phase(phase);
            while (act_r.size() != 0 && have_r && act_r[0] == last_r)
            begin
                void'(act_r.pop_front());
            end
            if (act_w.size() != 0 || exp_w.size() != 0 || cmd_w.size() != 0 || act_r.size() != 0 || exp_r.size() != 0)
                `uvm_error(get_type_name(), $sformatf("left over: WRITE %0d, expected %0d, without words %0d, READ %0d, expected %0d",
                                                      act_w.size(), exp_w.size(), cmd_w.size(), act_r.size(), exp_r.size()))
            if (next_due >= 0 && !uncertain && ddr5_cycle() > next_due + REF_LATE)
                `uvm_error(get_type_name(), "a due refresh was never sent")
            if (success + fail == 0)
                `uvm_error(get_type_name(), "nothing was compared")
        endfunction:check_phase

    endclass:ddr5_scoreboard

endpackage:ddr5_scoreboard_pkg

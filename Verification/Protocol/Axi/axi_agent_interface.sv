import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import axi_item_pkg::*;

// Instantiated in the block tops: active as the AXI manager, passive on an internal link.
interface axi_agent_interface
(
    input bit   clk,
    input logic rst
);
    localparam CLK = (CLK_PERIOD/10.0);
    localparam int TIMEOUT = 20000;

    wire  [AXI_AW-1:0]         MAWAddr;
    wire  [7:0]                MAWLen;
    wire  [CACHE_AXI_SIZE-1:0] MAWSize;
    wire  axi_burst_t          MAWBurst;
    wire                       MAWValid;
    wire  [AXI_DW-1:0]         MWData;
    wire  [AXI_DB-1:0]         MWStrb;
    wire                       MWLast;
    wire                       MWValid;
    wire                       MBReady;
    wire  [AXI_AW-1:0]         MARAddr;
    wire  [7:0]                MARLen;
    wire  [CACHE_AXI_SIZE-1:0] MARSize;
    wire  axi_burst_t          MARBurst;
    wire                       MARValid;
    wire                       MRReady;

    wire                       MAWReady;
    wire                       MWReady;
    wire  axi_resp_t           MBResp;
    wire                       MBValid;
    wire                       MARReady;
    wire  [AXI_DW-1:0]         MRRData;
    wire  axi_resp_t           MRRResp;
    wire                       MRRLast;
    wire                       MRRValid;

    wire  [AXI_IDW-1:0]        MAWId;
    wire  [AXI_IDW-1:0]        MARId;
    wire  [AXI_IDW-1:0]        MBId;
    wire  [AXI_IDW-1:0]        MRRId;

    axi_item wr_open, rd_open;
    axi_item finished [$];
    bit      enable = 1;

    bit          multi;
    bit          b_hold;
    bit          r_hold;
    axi_item     aw_q [$];
    axi_item     w_q [$];
    axi_item     b_q [$];
    axi_item     ar_q [$];
    axi_item     r_q [$];
    axi_item     mon_w [$];
    axi_item     mon_r [$];
    int unsigned uid_next;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        output MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        output MAWId, MARId;
        input  rst, MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
        input  MBId, MRRId;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst;
        input MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        input MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        input MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
        input MAWId, MARId, MBId, MRRId;
    endclocking:pck

    // Marks the time step of each driver clock event, so that a driver starts every item on an edge.
    always @(mck)
    begin
        -> clocked;
    end

    // Drives every VALID and READY of the manager low.
    task release_bus ();
        mck.MAWValid <= 1'b0;
        mck.MWValid <= 1'b0;
        mck.MBReady <= 1'b0;
        mck.MARValid <= 1'b0;
        mck.MRReady <= 1'b0;
    endtask:release_bus

    // Drives the manager signals to idle.
    task initialize ();
        mck.MAWAddr <= '0;
        mck.MAWLen <= '0;
        mck.MAWSize <= '0;
        mck.MAWBurst <= INCR;
        mck.MWData <= '0;
        mck.MWStrb <= '0;
        mck.MWLast <= 1'b0;
        mck.MARAddr <= '0;
        mck.MARLen <= '0;
        mck.MARSize <= '0;
        mck.MARBurst <= INCR;
        mck.MAWId <= '0;
        mck.MARId <= '0;
        release_bus();
    endtask:initialize

    // Offers the queued write addresses one after the other.
    task automatic run_aw ();
        axi_item it;
        @(mck);
        forever
        begin
            if (aw_q.size() == 0)
            begin
                wait (aw_q.size() != 0);
                @(mck);
            end
            it = aw_q[0];
            repeat (it.aw_delay) @(mck);
            mck.MAWId <= it.id;
            mck.MAWAddr <= it.addr;
            mck.MAWLen <= it.len;
            mck.MAWSize <= it.size;
            mck.MAWBurst <= it.burst;
            mck.MAWValid <= 1'b1;
            do
            begin
                @(mck);
            end
            while (mck.MAWReady !== 1'b1);
            mck.MAWValid <= 1'b0;
            void'(aw_q.pop_front());
        end
    endtask:run_aw

    // Lets n cycles pass with WVALID low, with random WDATA and WSTRB when the access asks for it.
    task automatic w_idle (axi_item it, int unsigned n);
        repeat (n)
        begin
            if (it.w_junk)
            begin
                mck.MWData <= AXI_DW'({$urandom(), $urandom()});
                mck.MWStrb <= AXI_DB'($urandom());
            end
            @(mck);
        end
    endtask:w_idle

    // Offers the data beats of the queued writes in address order.
    task automatic run_w ();
        axi_item it;
        @(mck);
        forever
        begin
            if (w_q.size() == 0)
            begin
                wait (w_q.size() != 0);
                @(mck);
            end
            it = w_q[0];
            w_idle(it, it.w_delay);
            for (int i = 0; i <= it.len; i++)
            begin
                if (i != 0)
                    w_idle(it, it.w_gap);
                mck.MWData <= it.wdata[i];
                mck.MWStrb <= it.wstrb[i];
                mck.MWLast <= (i == it.len);
                mck.MWValid <= 1'b1;
                do
                begin
                    @(mck);
                end
                while (mck.MWReady !== 1'b1);
                mck.MWValid <= 1'b0;
            end
            void'(w_q.pop_front());
        end
    endtask:run_w

    // Accepts the write responses; BREADY rises early, after BVALID or after the delay of the access, never while held.
    task automatic run_b ();
        axi_item it;
        @(mck);
        forever
        begin
            if (b_q.size() == 0)
            begin
                wait (b_q.size() != 0);
                @(mck);
            end
            it = b_q[0];
            if (!it.bready_early)
            begin
                while (it.ready_after_valid && mck.MBValid !== 1'b1) @(mck);
                repeat (it.b_delay) @(mck);
            end
            while (b_hold) @(mck);
            mck.MBReady <= 1'b1;
            do
            begin
                @(mck);
            end
            while (mck.MBValid !== 1'b1);
            mck.MBReady <= 1'b0;
            it.resp.push_back(mck.MBResp);
            it.done = 1;
            void'(b_q.pop_front());
        end
    endtask:run_b

    // Offers the queued read addresses one after the other.
    task automatic run_ar ();
        axi_item it;
        @(mck);
        forever
        begin
            if (ar_q.size() == 0)
            begin
                wait (ar_q.size() != 0);
                @(mck);
            end
            it = ar_q[0];
            repeat (it.aw_delay) @(mck);
            mck.MARId <= it.id;
            mck.MARAddr <= it.addr;
            mck.MARLen <= it.len;
            mck.MARSize <= it.size;
            mck.MARBurst <= it.burst;
            mck.MARValid <= 1'b1;
            do
            begin
                @(mck);
            end
            while (mck.MARReady !== 1'b1);
            mck.MARValid <= 1'b0;
            void'(ar_q.pop_front());
        end
    endtask:run_ar

    // Collects the read beats of the queued reads, with the RREADY stalls of each access.
    task automatic run_r ();
        axi_item it;
        int unsigned n;
        int unsigned stalled;
        bit rr;
        @(mck);
        forever
        begin
            if (r_q.size() == 0)
            begin
                wait (r_q.size() != 0);
                @(mck);
            end
            it = r_q[0];
            n = 0;
            stalled = 0;
            rr = 0;
            while (n <= it.len)
            begin
                if (r_hold || (n == it.r_stall_beat && stalled < it.r_stall))
                    rr = 0;
                else if (it.ready_after_valid)
                    rr = (mck.MRRValid === 1'b1) && !rr;
                else
                    rr = ($urandom_range(1, 100) <= it.rready_pct);
                mck.MRReady <= rr;
                @(mck);
                if (mck.MRRValid === 1'b1)
                begin
                    if (rr)
                    begin
                        it.rdata.push_back(mck.MRRData);
                        it.resp.push_back(mck.MRRResp);
                        n++;
                    end
                    else if (n == it.r_stall_beat)
                        stalled++;
                end
            end
            mck.MRReady <= 1'b0;
            it.done = 1;
            void'(r_q.pop_front());
        end
    endtask:run_r

    // Ends every queued access that reset cut off and empties the channel queues.
    function void abort_queued ();
        foreach (b_q[i])
        begin
            b_q[i].done = 1;
            b_q[i].aborted = 1;
        end
        foreach (r_q[i])
        begin
            r_q[i].done = 1;
            r_q[i].aborted = 1;
        end
        aw_q.delete();
        w_q.delete();
        b_q.delete();
        ar_q.delete();
        r_q.delete();
    endfunction:abort_queued

    // Runs one process for each channel of the queued mode; reset stops them and releases the bus.
    initial
    begin
        wait (multi);
        forever
        begin
            wait (rst === 1'b1);
            fork
                begin
                    fork
                        run_aw();
                        run_w();
                        run_b();
                        run_ar();
                        run_r();
                        @(negedge rst);
                    join_any
                    disable fork;
                end
            join
            abort_queued();
            release_bus();
        end
    end

    // Drives one access and its paired write until reset; a queued access only enters the channel queues.
    task automatic drv2intf (axi_item drv);
        if (drv.queued)
        begin
            if (drv.write)
            begin
                aw_q.push_back(drv);
                w_q.push_back(drv);
                b_q.push_back(drv);
            end
            else
            begin
                ar_q.push_back(drv);
                r_q.push_back(drv);
            end
            return;
        end
        wait (clocked.triggered);
        while (mck.rst !== 1'b1) @(mck);
        fork
            begin
                fork
                    begin
                        fork
                            if (drv.write)
                                drive_write(drv);
                            else
                                drive_read(drv);
                            if (drv.pair != null)
                                drive_write(drv.pair);
                        join
                    end
                    @(negedge rst);
                join_any
                disable fork;
            end
        join
        if (rst !== 1'b1)
            release_bus();
    endtask:drv2intf

    // Drives the AR channel of an item and collects its R beats.
    task automatic drive_read (axi_item drv);
        bit rr;
        int unsigned cycles = 0;
        if (drv.bready_early)
            mck.MBReady <= 1'b1;
        repeat(drv.aw_delay) @(mck);
        mck.MARAddr <= drv.addr;
        mck.MARLen <= drv.len;
        mck.MARSize <= drv.size;
        mck.MARBurst <= drv.burst;
        mck.MARValid <= 1'b1;
        do
        begin
            @(mck);
            cycles++;
        end
        while (!mck.MARReady && cycles < TIMEOUT);
        mck.MARValid <= 1'b0;
        rr = !drv.ready_after_valid && ($urandom_range(1, 100) <= drv.rready_pct);
        mck.MRReady <= rr;
        forever
        begin
            @(mck);
            cycles++;
            if (cycles >= TIMEOUT)
            begin
                `uvm_error("axi_driver", $sformatf("read did not finish: addr=%h len=%0d size=%0d", drv.addr, drv.len, drv.size))
                break;
            end
            if (mck.MRRValid && rr && mck.MRRLast)
                break;
            if (drv.ready_after_valid)
                rr = mck.MRRValid && !rr;
            else
                rr = ($urandom_range(1, 100) <= drv.rready_pct);
            mck.MRReady <= rr;
        end
        mck.MRReady <= 1'b0;
        if (drv.bready_early)
            mck.MBReady <= 1'b0;
    endtask:drive_read

    // AW and the W beats are driven independently, each after its own delay; a following write offers its first beat before this response.
    task automatic drive_write (axi_item drv, input int unsigned sent = 0);
        bit aw_v = 0;
        bit w_v = 0;
        bit aw_done = 0;
        bit w_done = (sent == drv.len + 1);
        bit b_r = 0;
        bit next_v = 0;
        int unsigned next_sent = 0;
        int unsigned wi = sent;
        int unsigned aw_cnt = drv.aw_delay;
        int unsigned w_cnt = drv.w_delay;
        int unsigned b_cnt = drv.b_delay;
        int unsigned cycles = 0;
        if (drv.bready_early)
        begin
            b_r = 1;
            mck.MBReady <= 1'b1;
        end
        forever
        begin
            if (!aw_done && !aw_v)
            begin
                if (aw_cnt == 0)
                begin
                    aw_v = 1;
                    mck.MAWAddr <= drv.addr;
                    mck.MAWLen <= drv.len;
                    mck.MAWSize <= drv.size;
                    mck.MAWBurst <= drv.burst;
                    mck.MAWValid <= 1'b1;
                end
                else
                    aw_cnt--;
            end
            if (!w_done && !w_v)
            begin
                if (w_cnt == 0)
                begin
                    w_v = 1;
                    mck.MWData <= drv.wdata[wi];
                    mck.MWStrb <= drv.wstrb[wi];
                    mck.MWLast <= (wi == drv.len);
                    mck.MWValid <= 1'b1;
                end
                else
                    w_cnt--;
            end
            if (aw_done && w_done && !next_v && drv.next_wr != null)
            begin
                next_v = 1;
                mck.MWData <= drv.next_wr.wdata[0];
                mck.MWStrb <= drv.next_wr.wstrb[0];
                mck.MWLast <= (drv.next_wr.len == 0);
                mck.MWValid <= 1'b1;
            end
            if (aw_done && w_done && !b_r && (!drv.ready_after_valid || mck.MBValid))
            begin
                if (b_cnt == 0)
                begin
                    b_r = 1;
                    mck.MBReady <= 1'b1;
                end
                else
                    b_cnt--;
            end
            @(mck);
            cycles++;
            if (cycles >= TIMEOUT)
            begin
                `uvm_error("axi_driver", $sformatf("write did not finish: addr=%h len=%0d size=%0d aw_done=%b w_done=%b wi=%0d b_r=%b", drv.addr, drv.len, drv.size, aw_done, w_done, wi, b_r))
                break;
            end
            if (aw_v && mck.MAWReady)
            begin
                aw_v = 0;
                aw_done = 1;
                mck.MAWValid <= 1'b0;
            end
            if (w_v && mck.MWReady)
            begin
                w_v = 0;
                wi++;
                w_cnt = drv.w_gap;
                mck.MWValid <= 1'b0;
                if (wi == drv.len + 1)
                    w_done = 1;
            end
            if (next_v && next_sent == 0 && mck.MWReady)
            begin
                next_sent = 1;
                mck.MWValid <= 1'b0;
            end
            if (b_r && mck.MBValid)
                break;
        end
        mck.MBReady <= 1'b0;
        if (drv.next_wr != null)
            drive_write(drv.next_wr, next_sent);
    endtask:drive_write

    // Publishes a copy of an open access for one of its events.
    function void publish (axi_item it, axi_event_t ev);
        axi_item c;
        c = axi_item::type_id::create("c");
        c.copy(it);
        c.ev = ev;
        finished.push_back(c);
    endfunction:publish

    // Creates the record of a new access with its serial number.
    function axi_item new_access ();
        axi_item it;
        it = axi_item::type_id::create("it");
        uid_next++;
        it.uid = uid_next;
        return it;
    endfunction:new_access

    // Rebuilds several open accesses of each direction, matches the responses by ID and publishes every event.
    function void monitor_queued ();
        int k;
        axi_item it;
        if (pck.rst !== 1'b1 || !enable)
        begin
            mon_w.delete();
            mon_r.delete();
            return;
        end
        if (pck.MWValid === 1'b1 && pck.MWReady === 1'b1)
        begin
            k = -1;
            foreach (mon_w[i])
            begin
                if (k < 0 && !mon_w[i].has_last)
                    k = i;
            end
            if (k < 0)
            begin
                mon_w.push_back(new_access());
                k = mon_w.size() - 1;
            end
            mon_w[k].wdata.push_back(pck.MWData);
            mon_w[k].wstrb.push_back(pck.MWStrb);
            mon_w[k].has_last = (pck.MWLast === 1'b1);
        end
        if (pck.MAWValid === 1'b1 && pck.MAWReady === 1'b1)
        begin
            k = -1;
            foreach (mon_w[i])
            begin
                if (k < 0 && !mon_w[i].has_addr)
                    k = i;
            end
            if (k < 0)
            begin
                mon_w.push_back(new_access());
                k = mon_w.size() - 1;
            end
            mon_w[k].set_address(1'b1, pck.MAWAddr, pck.MAWLen, pck.MAWSize, pck.MAWBurst);
            mon_w[k].id = pck.MAWId;
            mon_w[k].has_addr = 1;
            publish(mon_w[k], AXI_ADDR);
        end
        if (pck.MBValid === 1'b1)
        begin
            k = -1;
            foreach (mon_w[i])
            begin
                if (k < 0 && mon_w[i].has_addr && mon_w[i].id == pck.MBId)
                    k = i;
            end
            if (k < 0 && mon_w.size() != 0 && mon_w[0].has_addr)
                k = 0;
            if (k < 0)
                `uvm_error("axi_monitor", "write response without an accepted write address")
            else
            begin
                it = mon_w[k];
                if (!it.resp_seen)
                begin
                    it.resp_seen = 1;
                    it.rsp_id.push_back(pck.MBId);
                    it.resp.push_back(pck.MBResp);
                    publish(it, AXI_RESP);
                end
                if (pck.MBReady === 1'b1)
                begin
                    publish(it, AXI_DONE);
                    mon_w.delete(k);
                end
            end
        end
        if (pck.MARValid === 1'b1 && pck.MARReady === 1'b1)
        begin
            it = new_access();
            it.set_address(1'b0, pck.MARAddr, pck.MARLen, pck.MARSize, pck.MARBurst);
            it.id = pck.MARId;
            mon_r.push_back(it);
            publish(it, AXI_ADDR);
        end
        if (pck.MRRValid === 1'b1 && pck.MRReady === 1'b1)
        begin
            k = -1;
            foreach (mon_r[i])
            begin
                if (k < 0 && mon_r[i].id == pck.MRRId)
                    k = i;
            end
            if (k < 0 && mon_r.size() != 0)
                k = 0;
            if (k < 0)
                `uvm_error("axi_monitor", "read beat without an accepted read address")
            else
            begin
                it = mon_r[k];
                if (pck.MRRResp !== AXI_OKAY && $isunknown(pck.MRRData))
                    `uvm_error("axi_monitor", "unknown read data with an error response")
                it.rdata.push_back(pck.MRRData);
                it.resp.push_back(pck.MRRResp);
                it.rsp_id.push_back(pck.MRRId);
                if (pck.MRRLast === 1'b1)
                    it.rlast_beats = it.rdata.size();
                if (pck.MRRLast === 1'b1 || it.rdata.size() == it.len + 1)
                begin
                    publish(it, AXI_DONE);
                    mon_r.delete(k);
                end
            end
        end
    endfunction:monitor_queued

    // Rebuilds the accesses of both directions from the pins while enabled; reset drops the open ones.
    always @(pck)
    begin
        if (multi)
            monitor_queued();
        else if (pck.rst !== 1'b1 || !enable)
        begin
            wr_open = null;
            rd_open = null;
        end
        else
        begin
            if ((pck.MAWValid || pck.MWValid) && wr_open == null)
                wr_open = axi_item::type_id::create("wr_open");
            if (pck.MARValid && pck.MARReady)
            begin
                rd_open = axi_item::type_id::create("rd_open");
                rd_open.set_address(1'b0, pck.MARAddr, pck.MARLen, pck.MARSize, pck.MARBurst);
            end
            if (pck.MAWValid && pck.MAWReady)
                wr_open.set_address(1'b1, pck.MAWAddr, pck.MAWLen, pck.MAWSize, pck.MAWBurst);
            if (pck.MWValid && pck.MWReady)
            begin
                wr_open.wdata.push_back(pck.MWData);
                wr_open.wstrb.push_back(pck.MWStrb);
            end
            if (rd_open != null && wr_open != null)
            begin
                rd_open.overlapped = 1;
                wr_open.overlapped = 1;
            end
            if (pck.MRRValid && pck.MRReady && rd_open != null)
            begin
                rd_open.rdata.push_back(pck.MRRData);
                rd_open.resp.push_back(pck.MRRResp);
                if (pck.MRRLast)
                begin
                    finished.push_back(rd_open);
                    rd_open = null;
                end
            end
            if (pck.MBValid && pck.MBReady && wr_open != null)
            begin
                wr_open.resp.push_back(pck.MBResp);
                finished.push_back(wr_open);
                wr_open = null;
            end
        end
    end

    // Returns the next finished access.
    task intf2mon (axi_item mon);
        wait (finished.size() != 0);
        mon.copy(finished.pop_front());
    endtask:intf2mon

endinterface:axi_agent_interface

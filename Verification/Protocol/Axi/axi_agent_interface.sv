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
    localparam CLK = (CLK_PERIOD/5.0);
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

    axi_item wr_open, rd_open;
    axi_item finished [$];
    bit      enable = 1;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        output MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        input  rst, MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst;
        input MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        input MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        input MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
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
        release_bus();
    endtask:initialize

    // Drives one access, with its paired write in the same cycle when there is one, and drops both when reset asserts.
    task automatic drv2intf (axi_item drv);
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

    // Rebuilds the accesses of both directions from the pins while enabled; reset drops the open ones.
    always @(pck)
    begin
        if (pck.rst !== 1'b1 || !enable)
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

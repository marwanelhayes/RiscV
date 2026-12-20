import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import bus_item_pkg::*;

// Instantiated in bus_top as intf.
interface bus_interface
(
    input bit clk,
    input bit PClk,
    input bit CClk
);
    localparam CLK = (CLK_PERIOD/5.0);
    localparam int TIMEOUT = 20000;

    logic rst;
    logic                ProbeDone = 1'b0;
    logic [AW-1:0]       MAWAddr;
    logic [7:0]          MAWLen;
    logic [CACHE_AXI_SIZE-1:0] MAWSize;
    axi_burst_t          MAWBurst;
    logic                MAWValid;
    logic [DW-1:0]       MWData;
    logic [DB-1:0]       MWStrb;
    logic                MWLast;
    logic                MWValid;
    logic                MBReady;
    logic [AW-1:0]       MARAddr;
    logic [7:0]          MARLen;
    logic [CACHE_AXI_SIZE-1:0] MARSize;
    axi_burst_t          MARBurst;
    logic                MARValid;
    logic                MRReady;

    logic                MAWReady;
    logic                MWReady;
    axi_resp_t           MBResp;
    logic                MBValid;
    logic                MARReady;
    logic [DW-1:0]       MRRData;
    axi_resp_t           MRRResp;
    logic                MRRLast;
    logic                MRRValid;

    logic [3:0]          PSel;
    logic                PEnable;
    logic                PWrite, PSplit;
    logic [25:0]         PAddr;
    logic [31:0]         PWData;
    logic [3:0]          PStrb;
    logic [3:0]          PReady;
    logic [31:0]         PRData [4];

    logic                CPSel;
    logic                CPEnable;
    logic                CPWrite, CPSplit;
    logic [15:0]         CPAddr;
    logic [31:0]         CPWData;
    logic [3:0]          CPStrb;
    logic                CPReady;
    logic [31:0]         CPRData;

    bus_apb_t            apbq [$];

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        output MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        input  MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst;
        input MAWAddr, MAWLen, MAWSize, MAWBurst, MAWValid, MWData, MWStrb, MWLast, MWValid, MBReady;
        input MARAddr, MARLen, MARSize, MARBurst, MARValid, MRReady;
        input MAWReady, MWReady, MBResp, MBValid, MARReady, MRRData, MRRResp, MRRLast, MRRValid;
        input CPSel, CPEnable, CPWrite, CPSplit, CPAddr, CPWData, CPStrb, CPReady, CPRData;
    endclocking:pck

    clocking apck @(posedge PClk);
        default input #1step;
        input PSel, PEnable, PWrite, PSplit, PAddr, PWData, PStrb, PReady, PRData;
    endclocking:apck

    clocking cpck @(posedge CClk);
        default input #1step;
        input CPSel, CPEnable, CPWrite, CPSplit, CPAddr, CPWData, CPStrb, CPReady, CPRData;
    endclocking:cpck

    // Collects the completed transfers of the APB buses on PClk into the APB queue.
    always @(apck)
    begin
        for (int d = 0; d < 4; d++)
        begin
            if (apck.PSel[d] && apck.PEnable && apck.PReady[d])
            begin
                bus_apb_t x;
                x.dev = 2'(d);
                x.write = apck.PWrite;
                x.split = apck.PSplit;
                x.off = apck.PAddr;
                x.data = apck.PWrite ? apck.PWData : apck.PRData[d];
                x.strb = apck.PStrb;
                apbq.push_back(x);
            end
        end
    end

    // Collects the completed transfers of the CLINT APB bus on CClk into the APB queue.
    always @(cpck)
    begin
        if (cpck.CPSel && cpck.CPEnable && cpck.CPReady)
        begin
            bus_apb_t x;
            x.dev = 2'd1;
            x.write = cpck.CPWrite;
            x.split = cpck.CPSplit;
            x.off = cpck.CPAddr;
            x.data = cpck.CPWrite ? cpck.CPWData : cpck.CPRData;
            x.strb = cpck.CPStrb;
            apbq.push_back(x);
        end
    end

    // Drives all bus inputs idle, then releases the reset after five clock edges.
    task initialize ();
        rst <= 1'b0;
        MAWAddr <= '0;
        MAWLen <= '0;
        MAWSize <= '0;
        MAWBurst <= INCR;
        MAWValid <= 1'b0;
        MWData <= '0;
        MWStrb <= '0;
        MWLast <= 1'b0;
        MWValid <= 1'b0;
        MBReady <= 1'b0;
        MARAddr <= '0;
        MARLen <= '0;
        MARSize <= '0;
        MARBurst <= INCR;
        MARValid <= 1'b0;
        MRReady <= 1'b0;
        repeat(5) @(posedge clk);
        rst <= 1'b1;
        repeat(2) @(mck);
        wait (ProbeDone);
        @(mck);
    endtask:initialize

    // Drives one item onto the AXI bus as a reset pulse, an overlapped read and write, a write or a read.
    task drv2intf (bus_item drv);
        if (!drv.rst)
        begin
            @(mck);
            mck.rst <= 1'b0;
            repeat(3) @(mck);
            mck.rst <= 1'b1;
        end
        else if (drv.ovl && drv.ovl_wr != null)
        begin
            drive_overlap(drv);
        end
        else if (drv.write)
        begin
            drive_write(drv);
        end
        else
        begin
            drive_read(drv);
        end
    endtask:drv2intf

    // Presents the read of an item and its paired write in the same cycle.
    task automatic drive_overlap (bus_item drv);
        fork
            drive_read(drv);
            drive_write(drv.ovl_wr);
        join
    endtask:drive_overlap

    // Drives the AR channel of an item and collects its R beats.
    task automatic drive_read (bus_item drv);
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
        rr = ($urandom_range(1, 100) <= drv.rready_pct);
        mck.MRReady <= rr;
        forever
        begin
            @(mck);
            cycles++;
            if (cycles >= TIMEOUT)
            begin
                `uvm_error("bus_driver", $sformatf("read did not finish: addr=%h len=%0d size=%0d", drv.addr, drv.len, drv.size))
                break;
            end
            if (mck.MRRValid && rr && mck.MRRLast)
                break;
            rr = ($urandom_range(1, 100) <= drv.rready_pct);
            mck.MRReady <= rr;
        end
        mck.MRReady <= 1'b0;
        if (drv.bready_early)
            mck.MBReady <= 1'b0;
    endtask:drive_read

    // AW and the W beats are driven independently; each starts after its own delay.
    task automatic drive_write (bus_item drv);
        bit aw_v = 0;
        bit w_v = 0;
        bit aw_done = 0;
        bit w_done = 0;
        bit b_r = 0;
        int unsigned wi = 0;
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
            if (aw_done && w_done && !b_r)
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
                `uvm_error("bus_driver", $sformatf("write did not finish: addr=%h len=%0d size=%0d aw_done=%b w_done=%b wi=%0d b_r=%b", drv.addr, drv.len, drv.size, aw_done, w_done, wi, b_r))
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
            if (b_r && mck.MBValid)
                break;
        end
        mck.MBReady <= 1'b0;
    endtask:drive_write

    // Samples one AXI access and its APB transfers into the monitor item.
    task automatic intf2mon (bus_item mon);
        bit done = 0;
        mon.clear_outputs();
        mon.rst = 1'b1;
        while (!done)
        begin
            @(pck);
            if (!pck.rst)
            begin
                mon.rst = 1'b0;
                apbq.delete();
                return;
            end
            if (pck.MARValid && pck.MARReady)
            begin
                mon.write = 1'b0;
                mon.addr = pck.MARAddr;
                mon.len = pck.MARLen;
                mon.size = pck.MARSize;
                mon.burst = pck.MARBurst;
                mon.bready_seen = pck.MBReady;
                mon.ovl_seen = pck.MAWValid && pck.MWValid;
            end
            if (pck.MAWValid && pck.MAWReady)
            begin
                mon.write = 1'b1;
                mon.addr = pck.MAWAddr;
                mon.len = pck.MAWLen;
                mon.size = pck.MAWSize;
                mon.burst = pck.MAWBurst;
                mon.bready_seen = pck.MBReady;
            end
            if (pck.MWValid && pck.MWReady)
            begin
                mon.write = 1'b1;
                mon.wdata.push_back(pck.MWData);
                mon.wstrb.push_back(pck.MWStrb);
            end
            if (pck.MRRValid && pck.MRReady)
            begin
                mon.resp.push_back(pck.MRRResp);
                mon.rdata.push_back(pck.MRRData);
                if (pck.MRRLast)
                    done = 1;
            end
            if (pck.MBValid && pck.MBReady)
            begin
                mon.resp.push_back(pck.MBResp);
                done = 1;
            end
        end
        while (apbq.size() != 0)
        begin
            mon.apb.push_back(apbq.pop_front());
        end
    endtask:intf2mon

    modport RISC (clocking pck);

endinterface:bus_interface

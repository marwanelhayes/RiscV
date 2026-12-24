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

endinterface:bus_interface

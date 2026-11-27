// =============================================================================
// ptw_interface.sv
// -----------------------------------------------------------------------------
// PTW interface: DUT signals, clocking blocks, and the tasks used by the base
// driver/monitor (initialize, drv2intf, intf2mon).
//
// The interface also plays the memory behind the D-cache CPU port: a sparse
// image of PTEs answered after a random latency, PMP access faults on chosen
// PTE addresses, and the TLB behaviour of dropping a request once its refill or
// fault has come back. drv2intf runs one whole item (one or two walks);
// intf2mon returns when a walk completes (a refill, or a fault appearing).
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import ptw_item_pkg::*;

interface ptw_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic rst;

    // Requests: the driver holds ReqIh/ReqDh, the TLB drops them on refill or fault
    logic ReqIh, ReqDh;
    logic ReqI, ReqD;
    logic [FINAL_DATA_WIDTH-1:0] VAddrI, VAddrD;
    logic [21:0] SatpPpn;
    logic FaultClearI, FaultClearD;

    // D-cache port (memory side)
    logic PtwReadEn;
    logic [33:0] PtwAddr;
    logic PtwAddrFault;
    logic PtwReadDone;
    logic [31:0] PtwReadData;

    // Walker outputs
    logic RefillI, RefillD;
    logic [19:0] RefillVPN;
    logic [21:0] RefillPPN;
    logic RefillMega;
    logic [5:0] RefillFlags;
    logic FaultI, FaultAccI, FaultD, FaultAccD;
    logic PTWBusy;

    // Memory image, current item, latency and walk counter
    logic [31:0] mem [bit [31:0]];
    bit fault_at [bit [33:0]];
    bit img_tick;
    ptw_item cur;
    int unsigned max_lat;
    int unsigned lat_cnt;
    int unsigned walks_seen;

    logic RefillI_q, RefillD_q;

    assign ReqI = ReqIh && !RefillI_q && !FaultI;
    assign ReqD = ReqDh && !RefillD_q && !FaultD;

    always_ff @(posedge clk)
    begin
        RefillI_q <= RefillI;
        RefillD_q <= RefillD;
    end

    always @(PtwAddr or img_tick)
    begin
        PtwAddrFault = fault_at.exists(PtwAddr);
        PtwReadData  = mem.exists(PtwAddr[33:2]) ? mem[PtwAddr[33:2]] : 32'hx;
    end

    // Memory responder: PtwReadDone one cycle after a read has waited its latency
    always @(posedge clk)
    begin
        if (!rst)
        begin
            PtwReadDone <= 1'b0;
            lat_cnt     <= 0;
        end
        else if (PtwReadDone)
        begin
            PtwReadDone <= 1'b0;
            lat_cnt     <= $urandom_range(max_lat);
        end
        else if (PtwReadEn)
        begin
            if (lat_cnt == 0)
                PtwReadDone <= 1'b1;
            else
                lat_cnt <= lat_cnt - 1;
        end
    end

    // A PTE read must hit the image
    always @(posedge clk)
    begin
        if (rst && PtwReadEn && PtwReadDone && !mem.exists(PtwAddr[33:2]))
            `uvm_error("ptw_interface", $sformatf("PTE read of unmapped address %0h", PtwAddr))
    end

    // For clocking blocks the signal direction is with respect to the testbench
    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output ReqIh;
        output ReqDh;
        output VAddrI;
        output VAddrD;
        output SatpPpn;
        output FaultClearI;
        output FaultClearD;
        input RefillI;
        input RefillD;
        input FaultI;
        input FaultD;
        input PTWBusy;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst;
        input RefillI;
        input RefillD;
        input RefillVPN;
        input RefillPPN;
        input RefillMega;
        input RefillFlags;
        input FaultI;
        input FaultAccI;
        input FaultD;
        input FaultAccD;
    endclocking:pck

    task initialize;
        rst = 0;
        ReqIh <= 0;
        ReqDh <= 0;
        VAddrI <= 0;
        VAddrD <= 0;
        SatpPpn <= 0;
        FaultClearI <= 0;
        FaultClearD <= 0;
        max_lat = 0;
        repeat(5)
        begin
            @(mck);
        end
        mck.rst <= 1;
    endtask:initialize

    // One item: build the image, raise the requests, play the memory until every
    // requested walk has ended and every fault has been cleared
    task drv2intf (ptw_item drv);
        bit doneI, doneD;
        int holdI, holdD, watchdog;

        repeat($urandom_range(0, 2))
        begin
            @(mck);
        end
        @(mck);
        cur = drv;
        drv.fill_image(mem, fault_at);
        img_tick = !img_tick;
        max_lat = drv.Lat;
        walks_seen = 0;
        mck.SatpPpn <= drv.SatpPpn;
        mck.VAddrI <= drv.VAddr[0];
        mck.VAddrD <= drv.VAddr[1];
        mck.ReqIh <= drv.ReqI;
        mck.ReqDh <= drv.ReqD;
        doneI = !drv.ReqI;
        doneD = !drv.ReqD;
        holdI = -1;
        holdD = -1;
        watchdog = 0;
        while (!(doneI && doneD && holdI < 0 && holdD < 0 && !mck.FaultI && !mck.FaultD))
        begin
            @(mck);
            if (!doneI && (mck.RefillI || mck.FaultI))
            begin
                doneI = 1;
                mck.ReqIh <= 0;
                if (mck.FaultI)
                    holdI = drv.Hold;
            end
            if (!doneD && (mck.RefillD || mck.FaultD))
            begin
                doneD = 1;
                mck.ReqDh <= 0;
                if (mck.FaultD)
                    holdD = drv.Hold;
            end
            mck.FaultClearI <= 0;
            mck.FaultClearD <= 0;
            if (holdI == 0)
            begin
                mck.FaultClearI <= 1;
                holdI = -1;
            end
            else if (holdI > 0)
                holdI--;
            if (holdD == 0)
            begin
                mck.FaultClearD <= 1;
                holdD = -1;
            end
            else if (holdD > 0)
                holdD--;
            if (++watchdog > 300)
            begin
                `uvm_error("ptw_interface", "walk did not finish")
                mck.ReqIh <= 0;
                mck.ReqDh <= 0;
                break;
            end
        end
        mck.FaultClearI <= 0;
        mck.FaultClearD <= 0;
    endtask:drv2intf

    // Returns when a walk ends: a refill pulse or a fault rising
    task intf2mon (ptw_item mon);
        static bit prevI, prevD;
        bit endI, endD;

        forever
        begin
            @(pck);
            endI = pck.RefillI || (pck.FaultI && !prevI);
            endD = pck.RefillD || (pck.FaultD && !prevD);
            prevI = pck.FaultI;
            prevD = pck.FaultD;
            if (endI || endD)
                break;
        end
        mon.copy(cur);
        mon.Side        = endD;
        mon.Second      = (walks_seen != 0);
        walks_seen++;
        mon.RefillVPN   = pck.RefillVPN;
        mon.RefillPPN   = pck.RefillPPN;
        mon.RefillMega  = pck.RefillMega;
        mon.RefillFlags = pck.RefillFlags;
        if (endD ? pck.RefillD : pck.RefillI)
            mon.Kind = K_REFILL;
        else if (endD ? pck.FaultAccD : pck.FaultAccI)
            mon.Kind = K_ACC;
        else
            mon.Kind = K_PAGE;
    endtask:intf2mon

    modport RISC (clocking pck);

endinterface: ptw_interface

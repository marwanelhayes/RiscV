import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import ptw_item_pkg::*;

// Instantiated in ptw_top.
interface ptw_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic rst;

    logic ReqIh, ReqDh;
    logic ReqI, ReqD;
    logic [FINAL_DATA_WIDTH-1:0] VAddrI, VAddrD;
    vm_mode_t SatpMode;
    logic [MMU_PPN_W-1:0] SatpPpn;
    logic [MMU_ASID_W-1:0] SatpAsid;
    logic FaultClearI, FaultClearD;

    logic PtwReadEn;
    logic [MMU_PA_W-1:0] PtwAddr;
    logic PtwAddrFault;
    logic PtwReadDone;
    logic [FINAL_DATA_WIDTH-1:0] PtwReadData;

    logic RefillI, RefillD;
    logic [MMU_VPN_W-1:0] RefillVPN;
    logic [MMU_PPN_W-1:0] RefillPPN;
    logic [2:0] RefillLevel;
    logic [6:0] RefillFlags;
    logic [MMU_ASID_W-1:0] RefillAsid;
    logic FaultI, FaultAccI, FaultD, FaultAccD;
    logic PTWBusy;

    pte_mem_t mem;
    pa_set_t fault_at;
    bit img_tick;
    ptw_item cur;
    int unsigned max_lat;
    int unsigned lat_cnt;
    int unsigned walks_seen;

    logic RefillI_q, RefillD_q;

    assign ReqI = ReqIh && !RefillI_q && !FaultI;
    assign ReqD = ReqDh && !RefillD_q && !FaultD;

    // Registers the refill strobes for the next cycle.
    always_ff @(posedge clk)
    begin
        RefillI_q <= RefillI;
        RefillD_q <= RefillD;
    end

    // Returns the PTE and the fault flag for the current walk address from the memory image.
    always @(PtwAddr or img_tick)
    begin
        PtwAddrFault = fault_at.exists(PtwAddr);
        PtwReadData  = mem.exists(PtwAddr[MMU_PA_W-1:MMU_PTE_OFF_W]) ? mem[PtwAddr[MMU_PA_W-1:MMU_PTE_OFF_W]] : 'x;
    end

    // Asserts PtwReadDone one cycle after a read has waited its random latency.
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

    // Reports a PTE read of an unmapped address as an error.
    always @(posedge clk)
    begin
        if (rst && PtwReadEn && PtwReadDone && !mem.exists(PtwAddr[MMU_PA_W-1:MMU_PTE_OFF_W]))
            `uvm_error("ptw_interface", $sformatf("PTE read of unmapped address %0h", PtwAddr))
    end

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output ReqIh;
        output ReqDh;
        output VAddrI;
        output VAddrD;
        output SatpMode;
        output SatpPpn;
        output SatpAsid;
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
        input RefillLevel;
        input RefillFlags;
        input RefillAsid;
        input FaultI;
        input FaultAccI;
        input FaultD;
        input FaultAccD;
    endclocking:pck

    // Clears the request and reset signals.
    task initialize;
        rst = 0;
        ReqIh <= 0;
        ReqDh <= 0;
        VAddrI <= 0;
        VAddrD <= 0;
        SatpMode <= Bare;
        SatpPpn <= 0;
        SatpAsid <= 0;
        FaultClearI <= 0;
        FaultClearD <= 0;
        max_lat = 0;
        repeat(5)
        begin
            @(mck);
        end
        mck.rst <= 1;
    endtask:initialize

    // Plays one item: builds the memory image, raises the requests and serves reads until each walk ends.
    task drv2intf (ptw_item drv);
        bit doneI, doneD;
        int holdI, holdD, watchdog, other;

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
        mck.SatpMode <= drv.SatpMode;
        mck.SatpPpn <= drv.SatpPpn;
        mck.SatpAsid <= drv.SatpAsid;
        mck.VAddrI <= drv.VAddr[0];
        mck.VAddrD <= drv.VAddr[1];
        other = drv.OtherAt;
        mck.ReqIh <= drv.ReqI && (other == 0 || !drv.FirstD);
        mck.ReqDh <= drv.ReqD && (other == 0 || drv.FirstD);
        doneI = !drv.ReqI;
        doneD = !drv.ReqD;
        holdI = -1;
        holdD = -1;
        watchdog = 0;
        if (drv.ResetAt != 0)
        begin
            repeat (drv.ResetAt)
            begin
                @(mck);
                if (mck.RefillI)
                    mck.ReqIh <= 0;
                if (mck.RefillD)
                    mck.ReqDh <= 0;
            end
            mck.rst <= 0;
            mck.ReqIh <= 0;
            mck.ReqDh <= 0;
            repeat (2)
            begin
                @(mck);
            end
            mck.rst <= 1;
            return;
        end
        if (drv.ReqI != drv.ReqD)
        begin
            @(mck);
            mck.SatpMode <= drv.LateMode;
            mck.SatpPpn  <= drv.LatePpn;
            mck.SatpAsid <= drv.LateAsid;
        end
        while (!(doneI && doneD && holdI < 0 && holdD < 0 && !mck.FaultI && !mck.FaultD))
        begin
            @(mck);
            if (other != 0)
            begin
                other--;
                if (other == 0 && drv.FirstD)
                    mck.ReqIh <= 1;
                else if (other == 0)
                    mck.ReqDh <= 1;
            end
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
            if (++watchdog > 300 + 12 * drv.Lat + drv.Hold)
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

    // Samples the walk result into the monitor item when a walk ends.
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
        mon.RefillLevel = pck.RefillLevel;
        mon.RefillFlags = pck.RefillFlags;
        mon.RefillAsid  = pck.RefillAsid;
        if (endD ? pck.RefillD : pck.RefillI)
            mon.Kind = K_REFILL;
        else if (endD ? pck.FaultAccD : pck.FaultAccI)
            mon.Kind = K_ACC;
        else
            mon.Kind = K_PAGE;
    endtask:intf2mon

    modport RISC (clocking pck);

endinterface: ptw_interface

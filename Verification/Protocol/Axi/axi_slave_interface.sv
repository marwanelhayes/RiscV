import shared_pkg::*;
import axi_slave_item_pkg::*;

// Instantiated in soc_top as mem_intf: the run-time controls of the AXI memory model and its stall shim.
interface axi_slave_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    int unsigned               StallPct;
    bit                        ErrOn;
    bit [SOC_ADDR_WIDTH-1:0]   ErrBase;
    bit [SOC_ADDR_WIDTH-1:0]   ErrLast;
    axi_resp_t                 ErrResp = AXI_SLVERR;

    event changed;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output StallPct, ErrOn, ErrBase, ErrLast, ErrResp;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input StallPct, ErrOn, ErrBase, ErrLast, ErrResp;
    endclocking:pck

    // Takes the starting stall rate from the command line.
    initial
    begin
        void'($value$plusargs("AXI_STALL_PCT=%d", StallPct));
    end

    // Keeps the starting behaviour until the first item.
    task initialize ();
    endtask:initialize

    // Applies the behaviour of the item and holds it for its cycles.
    task drv2intf (axi_slave_item drv);
        mck.StallPct <= drv.StallPct;
        mck.ErrOn    <= drv.ErrOn;
        mck.ErrBase  <= drv.ErrBase;
        mck.ErrLast  <= drv.ErrLast;
        mck.ErrResp  <= drv.ErrResp;
        repeat(2) @(mck);
        -> changed;
        repeat(drv.Cycles) @(mck);
    endtask:drv2intf

    // Waits for the next change and returns the new behaviour.
    task intf2mon (axi_slave_item mon);
        @(changed);
        mon.StallPct = pck.StallPct;
        mon.ErrOn = pck.ErrOn;
        mon.ErrBase = pck.ErrBase;
        mon.ErrLast = pck.ErrLast;
        mon.ErrResp = pck.ErrResp;
    endtask:intf2mon

endinterface:axi_slave_interface

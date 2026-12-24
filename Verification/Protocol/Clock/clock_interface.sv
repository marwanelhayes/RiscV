import shared_pkg::*;
import clock_item_pkg::*;

// Instantiated in the block tops as clk_intf.
interface clock_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    logic        rst;
    bit          tick = 1;
    int unsigned ratio = 4;

    logic        last_rst;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst;
    endclocking:pck

    // Marks the time step of each driver clock event, so that a driver starts every item on an edge.
    always @(mck)
    begin
        -> clocked;
    end

    // Holds tick high through the first reset, then drives one slow period per ratio clock cycles.
    initial
    begin
        wait (rst === 1'b1);
        forever
        begin
            repeat (ratio / 2) @(negedge clk);
            tick = 0;
            repeat (ratio - ratio / 2) @(negedge clk);
            tick = 1;
        end
    end

    // Drives reset low for a few cycles and then releases it on a clock edge.
    task initialize ();
        rst <= 1'b0;
        repeat(5) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    // Holds the reset level of the item for its cycles, from a clock edge or at once after its skew, then leaves reset released.
    task drv2intf (clock_item drv);
        if(drv.Async)
        begin
            #(drv.Skew);
            rst <= drv.rst;
        end
        wait (clocked.triggered);
        mck.rst <= drv.rst;
        if(drv.Ratio != 0)
            ratio = drv.Ratio;
        repeat(drv.Cycles) @(mck);
        mck.rst <= 1'b1;
    endtask:drv2intf

    // Waits for the next reset edge and returns the level that ended with its length.
    task intf2mon (clock_item mon);
        mon.Cycles = 0;
        mon.Async = 0;
        mon.Skew = 0;
        do
        begin
            last_rst = pck.rst;
            @(pck);
            mon.Cycles++;
        end
        while (last_rst === 1'bx || pck.rst === last_rst);
        mon.rst = last_rst;
        mon.Ratio = ratio;
    endtask:intf2mon

endinterface:clock_interface

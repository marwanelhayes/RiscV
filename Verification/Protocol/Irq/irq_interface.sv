import shared_pkg::*;
import irq_item_pkg::*;

// Instantiated in the block tops as irq_intf.
interface irq_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    wire  [31:0] Lines;

    logic [31:0] last_lines;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output Lines;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input Lines;
    endclocking:pck

    // Marks the time step of each driver clock event, so that a driver starts every item on an edge.
    always @(mck)
    begin
        -> clocked;
    end

    // Drives every line low.
    task initialize ();
        mck.Lines <= '0;
    endtask:initialize

    // Waits the delay of the item and drives its lines: for one cycle and then on, or as a pulse of its hold cycles.
    task drv2intf (irq_item drv);
        wait (clocked.triggered);
        repeat(drv.Delay) @(mck);
        mck.Lines <= drv.Lines;
        if(drv.Hold == 0)
        begin
            @(mck);
        end
        else
        begin
            repeat(drv.Hold) @(mck);
            mck.Lines <= '0;
        end
    endtask:drv2intf

    // Waits for the next change of the lines and returns the levels that ended with their length.
    task intf2mon (irq_item mon);
        mon.Delay = 0;
        mon.Hold = 0;
        do
        begin
            last_lines = pck.Lines;
            @(pck);
            mon.Hold++;
        end
        while ($isunknown(last_lines) || pck.Lines === last_lines);
        mon.Lines = last_lines;
    endtask:intf2mon

endinterface:irq_interface

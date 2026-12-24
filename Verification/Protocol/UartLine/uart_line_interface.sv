import shared_pkg::*;
import uart_line_item_pkg::*;

// Instantiated in the block tops as line_intf.
interface uart_line_interface (input bit clk);

    localparam CLK = (CLK_PERIOD/5.0);

    wire  [7:0] RxByte;
    wire        RxValid;

    wire  [7:0] TxByte;
    wire        TxValid;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output RxByte, RxValid;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input RxByte, RxValid, TxByte, TxValid;
    endclocking:pck

    // Marks the time step of each driver clock event, so that a driver starts every item on an edge.
    always @(mck)
    begin
        -> clocked;
    end

    // Drives the receive line to idle.
    task initialize ();
        mck.RxByte <= '0;
        mck.RxValid <= 1'b0;
    endtask:initialize

    // Waits the delay of the item and then drives its byte for one cycle.
    task drv2intf (uart_line_item drv);
        wait (clocked.triggered);
        repeat(drv.Delay) @(mck);
        mck.RxByte <= drv.RxByte;
        mck.RxValid <= 1'b1;
        @(mck);
        mck.RxValid <= 1'b0;
    endtask:drv2intf

    // Waits for the next cycle with a byte on either line and returns both lines.
    task intf2mon (uart_line_item mon);
        mon.Delay = 0;
        @(pck);
        while (pck.RxValid !== 1'b1 && pck.TxValid !== 1'b1)
        begin
            mon.Delay++;
            @(pck);
        end
        mon.RxByte = pck.RxByte;
        mon.RxValid = pck.RxValid;
        mon.TxByte = pck.TxByte;
        mon.TxValid = pck.TxValid;
    endtask:intf2mon

endinterface:uart_line_interface

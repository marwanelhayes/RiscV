import shared_pkg::*;
import apb_item_pkg::*;

// Instantiated in the block tops as apb_intf.
interface apb_interface
(
    input bit   clk,
    input logic PResetn
);
    localparam CLK = (CLK_PERIOD/5.0);

    wire         PSel;
    wire         PEnable;
    wire         PWrite;
    wire  [31:0] PAddr;
    wire  [31:0] PWData;
    wire  [3:0]  PStrb;
    wire         PAUser;

    wire  [31:0] PRData;
    wire         PReady;
    wire         PSlvErr;

    event clocked;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output PSel, PEnable, PWrite, PAddr, PWData, PStrb, PAUser;
        input  PResetn, PRData, PReady, PSlvErr;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input PResetn, PSel, PEnable, PWrite, PAddr, PWData, PStrb, PAUser;
        input PRData, PReady, PSlvErr;
    endclocking:pck

    // Marks the time step of each driver clock event, so that a driver starts every item on an edge.
    always @(mck)
    begin
        -> clocked;
    end

    // Drives the requester signals to idle and waits for the end of the first reset.
    task initialize ();
        mck.PSel <= 1'b0;
        mck.PEnable <= 1'b0;
        mck.PWrite <= 1'b0;
        mck.PAddr <= '0;
        mck.PWData <= '0;
        mck.PStrb <= '0;
        mck.PAUser <= 1'b0;
        do
        begin
            @(mck);
        end
        while (mck.PResetn !== 1'b1);
    endtask:initialize

    // Drives one transfer with its wait states, returns the response and then holds the idle gap of the item.
    task drv2intf (apb_item drv);
        wait (clocked.triggered);
        mck.PSel <= 1'b1;
        mck.PEnable <= 1'b0;
        mck.PWrite <= drv.PWrite;
        mck.PAddr <= drv.PAddr;
        mck.PWData <= drv.PWData;
        mck.PStrb <= drv.PStrb;
        mck.PAUser <= drv.PAUser;
        @(mck);
        mck.PEnable <= 1'b1;
        do
        begin
            @(mck);
        end
        while (mck.PReady !== 1'b1);
        drv.PRData = mck.PRData;
        drv.PSlvErr = mck.PSlvErr;
        mck.PSel <= 1'b0;
        mck.PEnable <= 1'b0;
        repeat(drv.Gap) @(mck);
    endtask:drv2intf

    // Waits for the next completed transfer and returns it with its wait states and the idle cycles before it.
    task intf2mon (apb_item mon);
        mon.Waits = 0;
        mon.Idle = 0;
        @(pck);
        while (!(pck.PResetn === 1'b1 && pck.PSel === 1'b1 && pck.PEnable === 1'b1 && pck.PReady === 1'b1))
        begin
            if(pck.PResetn !== 1'b1)
                mon.Waits = 0;
            else if(pck.PSel === 1'b1 && pck.PEnable === 1'b1)
                mon.Waits++;
            else if(pck.PSel !== 1'b1)
                mon.Idle++;
            @(pck);
        end
        mon.PWrite = pck.PWrite;
        mon.PAddr = pck.PAddr;
        mon.PWData = pck.PWData;
        mon.PStrb = pck.PStrb;
        mon.PAUser = pck.PAUser;
        mon.PRData = pck.PRData;
        mon.PSlvErr = pck.PSlvErr;
    endtask:intf2mon

endinterface:apb_interface

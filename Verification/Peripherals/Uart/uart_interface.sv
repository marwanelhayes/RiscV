import shared_pkg::*;
import uart_item_pkg::*;

// Instantiated in uart_top as intf.
interface uart_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic             rst;
    logic             PSel;
    logic             PEnable;
    logic             PWrite;
    logic [7:0]       PAddr;
    logic [31:0]      PWData;
    logic [3:0]       PStrb;
    logic [7:0]       RxByte;
    logic             RxValid;

    logic [31:0]      PRData;
    logic             PReady;
    logic             PSlvErr;
    logic [7:0]       TxByte;
    logic             TxValid;
    logic             Irq;

    logic [CNT_W-1:0] RxCount;
    logic             Dlab;
    logic             ThrePending;
    logic [3:0]       Ier;
    logic             FifoEn;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, RxByte, RxValid;
        input  PRData, PReady, PSlvErr, TxByte, TxValid, Irq;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, RxByte, RxValid;
        input PRData, PReady, PSlvErr, TxByte, TxValid, Irq;
        input RxCount, Dlab, ThrePending, Ier, FifoEn;
    endclocking:pck

    // Drives all APB master inputs and the reset to their idle values.
    task initialize ();
        rst <= 1'b0;
        PSel <= 1'b0;
        PEnable <= 1'b0;
        PWrite <= 1'b0;
        PAddr <= '0;
        PWData <= '0;
        PStrb <= '0;
        RxByte <= '0;
        RxValid <= 1'b0;
        repeat(5) @(posedge clk);
        rst <= 1'b1;
    endtask:initialize

    // Drives one APB transfer from a UART item on the master clock.
    task drv2intf (uart_item drv);
        logic [31:0] wdata;
        logic [3:0]  strb;
        int unsigned lane;
        lane = drv.PAddr[1:0];
        wdata = drv.PWData;
        strb = drv.PStrb;
        if(drv.kind == K_RAL)
        begin
            if(drv.PWrite)
            begin
                wdata = 32'(drv.PWData[7:0]) << (8*lane);
                strb = 4'b0001 << lane;
            end
            else
            begin
                strb = 4'b0000;
            end
        end
        mck.rst <= drv.rst;
        mck.PSel <= drv.is_transfer();
        mck.PEnable <= 1'b0;
        mck.PWrite <= drv.PWrite;
        mck.PAddr <= drv.PAddr;
        mck.PWData <= wdata;
        mck.PStrb <= strb;
        mck.RxByte <= drv.RxByte;
        mck.RxValid <= drv.is_transfer() ? 1'b0 : drv.RxValid;
        @(mck);
        if(drv.is_transfer())
        begin
            mck.PEnable <= 1'b1;
            mck.RxValid <= drv.RxValid;
            @(mck);
            drv.PRData = (drv.kind == K_RAL && !drv.PWrite) ? (mck.PRData >> (8*lane)) : mck.PRData;
            drv.PReady = mck.PReady;
            drv.PSlvErr = mck.PSlvErr;
        end
        mck.PSel <= 1'b0;
        mck.PEnable <= 1'b0;
        mck.RxValid <= 1'b0;
    endtask:drv2intf

    // Samples one APB cycle into a UART item on the monitor clock.
    task intf2mon (uart_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.PSel = pck.PSel;
        mon.PEnable = pck.PEnable;
        mon.PWrite = pck.PWrite;
        mon.PAddr = pck.PAddr;
        mon.PWData = pck.PWData;
        mon.PStrb = pck.PStrb;
        mon.RxByte = pck.RxByte;
        mon.RxValid = pck.RxValid;
        mon.PRData = pck.PRData;
        mon.PReady = pck.PReady;
        mon.PSlvErr = pck.PSlvErr;
        mon.TxByte = pck.TxByte;
        mon.TxValid = pck.TxValid;
        mon.Irq = pck.Irq;
        mon.RxCount = pck.RxCount;
        mon.Dlab = pck.Dlab;
        mon.ThrePending = pck.ThrePending;
        mon.Ier = pck.Ier;
        mon.FifoEn = pck.FifoEn;
    endtask:intf2mon

endinterface:uart_interface

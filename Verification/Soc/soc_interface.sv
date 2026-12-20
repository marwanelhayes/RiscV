import shared_pkg::*;

// Instantiated in soc_top as intf.
interface soc_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic               rst;
    logic [7:0]         UartRxByte;
    logic               UartRxValid;

    logic [7:0]         UartTxByte;
    logic               UartTxValid;
    logic               SimFinish;
    logic               SimPass;
    logic [15:0]        SimCode;

    logic [63:0]        Minstret;
    logic [63:0]        PcM;
    logic [1:0]         Priv;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, UartRxByte, UartRxValid;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, UartTxByte, UartTxValid, SimFinish, SimPass, SimCode, Minstret, PcM, Priv;
    endclocking:pck

    // Holds reset low for five clock edges, then releases it.
    task initialize ();
        rst <= 1'b0;
        UartRxByte <= '0;
        UartRxValid <= 1'b0;
        repeat(5) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    // Drives one RX byte on the UART input for one clock, after Delay clocks.
    task rx_byte (int Delay, logic [7:0] Byte);
        repeat(Delay) @(mck);
        mck.UartRxByte <= Byte;
        mck.UartRxValid <= 1'b1;
        @(mck);
        mck.UartRxValid <= 1'b0;
    endtask:rx_byte

endinterface:soc_interface

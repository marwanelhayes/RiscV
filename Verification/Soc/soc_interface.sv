// =============================================================================
// soc_interface.sv
// -----------------------------------------------------------------------------
// SoC bench interface (card B7 W6): reset and the UART RX input driven by the
// test (clocking block mck), the UART TX stream and the sifive,test0 finisher
// sampled every clock (clocking block pck). Contract: Verification/Soc/README.md.
// =============================================================================
import shared_pkg::*;

interface soc_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT input signals ──────────────────────────────────────────────────
    logic               rst;
    logic [7:0]         UartRxByte;
    logic               UartRxValid;

    // ─── DUT output signals ─────────────────────────────────────────────────
    logic [7:0]         UartTxByte;
    logic               UartTxValid;
    logic               SimFinish;
    logic               SimPass;
    logic [15:0]        SimCode;

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst, UartRxByte, UartRxValid;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;
        input rst, UartTxByte, UartTxValid, SimFinish, SimPass, SimCode;
    endclocking:pck

    // Reset low for a few cycles, then released; ends on a clock edge
    task initialize ();
        rst <= 1'b0;
        UartRxByte <= '0;
        UartRxValid <= 1'b0;
        repeat(5) @(mck);
        mck.rst <= 1'b1;
    endtask:initialize

    // One RX byte on the UART input for one clock, Delay clocks after the call
    task rx_byte (int Delay, logic [7:0] Byte);
        repeat(Delay) @(mck);
        mck.UartRxByte <= Byte;
        mck.UartRxValid <= 1'b1;
        @(mck);
        mck.UartRxValid <= 1'b0;
    endtask:rx_byte

endinterface:soc_interface

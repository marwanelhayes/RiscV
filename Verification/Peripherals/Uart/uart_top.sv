// =============================================================================
// uart_top.sv
// -----------------------------------------------------------------------------
// Stand-alone UART unit testbench: uart_16550 behind the APB master of
// uart_interface, with the bound assertions, the DUT state taps for coverage and
// the register-model backdoor root (uart_top.DUT).
// =============================================================================
module uart_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import uart_test_pkg::*;

    localparam int UART_OFF_W = 8;      // 256 B window (card B7, W3c)

    bit clk;

    uart_interface intf (clk);

    uart_16550 #(.OFF_W(UART_OFF_W), .RX_DEPTH(UART_RX_DEPTH)) DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .PSel(intf.PSel),
        .PEnable(intf.PEnable),
        .PWrite(intf.PWrite),
        .PAddr(intf.PAddr),
        .PWData(intf.PWData),
        .PStrb(intf.PStrb),
        .PRData(intf.PRData),
        .PReady(intf.PReady),
        .PSlvErr(intf.PSlvErr),
        .TxByte(intf.TxByte),
        .TxValid(intf.TxValid),
        .RxByte(intf.RxByte),
        .RxValid(intf.RxValid),
        .Irq(intf.Irq)
    );

    // State taps for the coverage subscriber
    assign intf.RxCount     = DUT.RxCount;
    assign intf.Dlab        = DUT.Dlab;
    assign intf.ThrePending = DUT.ThrePending;
    assign intf.Ier         = DUT.Ier;
    assign intf.FifoEn      = DUT.FifoEn;

    // Timing assertions (Verification/Peripherals/Uart/uart_sva.sv)
    bind uart_16550 uart_sva #(.OFF_W(OFF_W), .RX_DEPTH(RX_DEPTH)) UartSva (.*);

    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    initial
    begin
        uvm_config_db #(virtual uart_interface)::set(null, "", "INTF", intf);
        run_test("uart_test");
    end

endmodule

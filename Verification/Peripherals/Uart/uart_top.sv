// Used by the UART simulation as the top module.
module uart_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import uart_test_pkg::*;

    localparam int UART_OFF_W = 8;

    bit clk;

    clock_interface clk_intf (clk);
    apb_interface apb_intf (clk, clk_intf.rst);
    uart_line_interface line_intf (clk);

    uart_16550 #(.OFF_W(UART_OFF_W), .RX_DEPTH(UART_RX_DEPTH)) DUT
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .PSel(apb_intf.PSel),
        .PEnable(apb_intf.PEnable),
        .PWrite(apb_intf.PWrite),
        .PAddr(apb_intf.PAddr[UART_OFF_W-1:0]),
        .PWData(apb_intf.PWData),
        .PStrb(apb_intf.PStrb),
        .PRData(apb_intf.PRData),
        .PReady(apb_intf.PReady),
        .PSlvErr(apb_intf.PSlvErr),
        .TxByte(line_intf.TxByte),
        .TxValid(line_intf.TxValid),
        .RxByte(line_intf.RxByte),
        .RxValid(line_intf.RxValid),
        .Irq()
    );

    bind uart_16550 uart_sva #(.OFF_W(OFF_W), .RX_DEPTH(RX_DEPTH)) UartSva (.*);
    bind uart_16550 APB_Assertions #(.OFF_W(OFF_W)) ApbSva (.*, .PSelAny(PSel));
    bind uart_16550 uart_interface Tap (.*);

    // Generates the clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Sets the interface handle and runs the UART test.
    initial
    begin
        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB_INTF", apb_intf);
        uvm_config_db #(virtual uart_line_interface)::set(null, "", "LINE_INTF", line_intf);
        uvm_config_db #(virtual uart_interface)::set(null, "", "INTF", DUT.Tap);
        run_test("uart_test");
    end

endmodule

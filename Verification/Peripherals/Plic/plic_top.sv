// Used by the PLIC simulation as the top module.
module plic_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import plic_test_pkg::*;
    import plic_item_pkg::*;
    import shared_pkg::*;

    bit clk;

    clock_interface clk_intf (clk);
    apb_interface apb_intf (clk, clk_intf.rst);
    irq_interface irq_intf (clk);

    plic #(.SOURCES(PLIC_SOURCES), .PRIO_W(PLIC_PRIO_W), .OFF_W(PLIC_OFF_W)) DUT
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .PSel(apb_intf.PSel),
        .PEnable(apb_intf.PEnable),
        .PWrite(apb_intf.PWrite),
        .PAddr(apb_intf.PAddr[PLIC_OFF_W-1:0]),
        .PWData(apb_intf.PWData),
        .PStrb(apb_intf.PStrb),
        .PRData(apb_intf.PRData),
        .PReady(apb_intf.PReady),
        .PSlvErr(apb_intf.PSlvErr),
        .IrqSources(irq_intf.Lines[PLIC_SOURCES:1]),
        .MExtIrq(),
        .SExtIrq()
    );

    bind plic plic_sva #(.SOURCES(SOURCES), .PRIO_W(PRIO_W), .OFF_W(OFF_W)) PlicSva (.*);
    bind plic APB_Assertions #(.OFF_W(OFF_W)) ApbSva (.*, .PSelAny(PSel));
    bind plic plic_interface Tap (.*);

    // Generates the clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Sets the interface handle and runs the PLIC test.
    initial
    begin
        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB_INTF", apb_intf);
        uvm_config_db #(virtual irq_interface)::set(null, "", "IRQ_INTF", irq_intf);
        uvm_config_db #(virtual plic_interface)::set(null, "", "INTF", DUT.Tap);
        run_test("plic_test");
    end

endmodule

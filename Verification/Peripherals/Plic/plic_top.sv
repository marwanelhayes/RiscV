// Used by the PLIC simulation as the top module.
module plic_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import plic_test_pkg::*;
    import plic_item_pkg::*;
    import shared_pkg::*;

    bit clk;

    plic_interface intf (clk);

    plic #(.SOURCES(PLIC_SOURCES), .PRIO_W(PLIC_PRIO_W), .OFF_W(PLIC_OFF_W)) DUT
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
        .IrqSources(intf.IrqSources),
        .MExtIrq(intf.MExtIrq),
        .SExtIrq(intf.SExtIrq)
    );

    bind plic plic_sva #(.SOURCES(SOURCES), .PRIO_W(PRIO_W), .OFF_W(OFF_W)) PlicSva (.*);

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
        uvm_config_db #(virtual plic_interface)::set(null, "", "INTF", intf);
        run_test("plic_test");
    end

endmodule

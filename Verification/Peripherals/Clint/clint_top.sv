// Used by regress.sh as the Questa top module of the CLINT bench.
module clint_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clint_test_pkg::*;
    import shared_pkg::*;

    bit clk;

    clock_interface clk_intf (clk);
    apb_interface apb_intf (clk, clk_intf.rst);

    clint DUT
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .rtc_i(clk_intf.tick),
        .PSplit(apb_intf.PAUser),
        .PSel(apb_intf.PSel),
        .PEnable(apb_intf.PEnable),
        .PWrite(apb_intf.PWrite),
        .PAddr(apb_intf.PAddr[15:0]),
        .PWData(apb_intf.PWData),
        .PStrb(apb_intf.PStrb),
        .PRData(apb_intf.PRData),
        .PReady(apb_intf.PReady),
        .PSlvErr(apb_intf.PSlvErr),
        .MTimerIrq(),
        .MSoftIrq(),
        .MTime()
    );

    bind clint clint_sva ClintSva (.*);
    bind clint APB_Assertions #(.OFF_W(OFF_W)) ApbSva (.*, .PSelAny(PSel));
    bind clint clint_interface Tap (.*);

    // Drive the APB sampling clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Registers the interface in the UVM config database and starts the test.
    initial
    begin
        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB_INTF", apb_intf);
        uvm_config_db #(virtual clint_interface)::set(null, "", "INTF", DUT.Tap);
        run_test("clint_test");
    end

endmodule

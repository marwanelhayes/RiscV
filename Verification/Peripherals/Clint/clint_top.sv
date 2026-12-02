// =============================================================================
// clint_top.sv
// -----------------------------------------------------------------------------
// CLINT top-level testbench module for UVM verification. TIMEBASE_DIV = 3 so the
// tick divider is exercised (the SoC runs DIV = 1); the predictor gets the same
// value through the config db.
// =============================================================================
module clint_top #(parameter int TIMEBASE_DIV = 3);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clint_test_pkg::*;
    import shared_pkg::*;

    bit clk;

    clint_interface intf (clk);

    clint #(.TIMEBASE_DIV(TIMEBASE_DIV)) DUT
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
        .MTimerIrq(intf.MTimerIrq),
        .MSoftIrq(intf.MSoftIrq),
        .MTime(intf.MTime)
    );

    // Timing and register assertions (Verification/Peripherals/Clint/clint_sva.sv)
    bind clint clint_sva #(.TIMEBASE_DIV(TIMEBASE_DIV)) ClintSva (.*);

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
        uvm_config_db #(int)::set(null, "*", "TIMEBASE_DIV", TIMEBASE_DIV);
        uvm_config_db #(virtual clint_interface)::set(null, "", "INTF", intf);
        run_test("clint_test");
    end

endmodule

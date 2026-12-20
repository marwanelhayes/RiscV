// Used by regress.sh as the Questa top module of the CLINT bench.
module clint_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clint_test_pkg::*;
    import shared_pkg::*;

    bit clk;

    clint_interface intf (clk);

    clint DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .rtc_i(intf.rtc_i),
        .PSplit(intf.PSplit),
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

    bind clint clint_sva ClintSva (.*);

    // Keep rtc_i high through reset, then drive both levels for at least two sampling edges.
    initial
    begin
        wait (intf.rst === 1'b1);
        forever
        begin
            repeat (intf.ratio / 2) @(negedge clk);
            intf.rtc_i = 0;
            repeat (intf.ratio - intf.ratio / 2) @(negedge clk);
            intf.rtc_i = 1;
        end
    end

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
        uvm_config_db #(virtual clint_interface)::set(null, "", "INTF", intf);
        run_test("clint_test");
    end

endmodule

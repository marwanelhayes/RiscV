// =============================================================================
// pmp_top.sv
// -----------------------------------------------------------------------------
// Stand-alone PMP unit testbench, including bound assertions and monitored
// range classifications for functional coverage.
// =============================================================================
module pmp_top;

    import uvm_pkg::*;
    import shared_pkg::*;
    import pmp_test_pkg::*;

    bit clk;
    always #(CLK_PERIOD/2) clk = !clk;

    pmp_interface intf (clk);
    pmp #(.ENTRIES(PMP_ENTRIES), .ADDR_W(PMP_ADDR_W)) DUT
    (
        .PAddr(intf.PAddr),
        .ExtraGrains(intf.ExtraGrains),
        .IsFetch(intf.IsFetch),
        .IsStore(intf.IsStore),
        .Mode(intf.Mode),
        .PmpCfg(intf.PmpCfg),
        .PmpAddr(intf.PmpAddr),
        .Allow(intf.Allow)
    );

    bind pmp pmp_sva #(.ENTRIES(ENTRIES)) PmpSva (.*);
    assign intf.Winner = DUT.PmpSva.Winner;
    assign intf.Partial = DUT.PmpSva.Partial;
    assign intf.MidOutside = DUT.PmpSva.MidOutside;

    initial
    begin
        uvm_config_db #(virtual pmp_interface)::set(null, "", "INTF", intf);
        run_test("pmp_test");
    end

endmodule

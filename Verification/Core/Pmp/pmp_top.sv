// Used by the simulator as the top-level testbench.
module pmp_top;

    import uvm_pkg::*;
    import shared_pkg::*;
    import pmp_test_pkg::*;

    bit clk;
    // Generates the clock.
    always #(CLK_PERIOD/2) clk = !clk;

    pmp_interface intf (clk);

    logic [PMP_ADDR_W:0] PmpNapotMask [PMP_ENTRIES];
    // Computes the NAPOT granule mask of each PMP entry from its address.
    always_comb
    begin
        for (int i = 0; i < PMP_ENTRIES; i++)
        begin
            PmpNapotMask[i] = ~({1'b0, intf.PmpAddr[i]} ^ ({1'b0, intf.PmpAddr[i]} + 1'b1));
        end
    end
    pmp #(.ENTRIES(PMP_ENTRIES), .ADDR_W(PMP_ADDR_W)) DUT
    (
        .PAddr(intf.PAddr),
        .ExtraGrains(intf.ExtraGrains),
        .IsFetch(intf.IsFetch),
        .IsStore(intf.IsStore),
        .Mode(intf.Mode),
        .PmpCfg(intf.PmpCfg),
        .PmpAddr(intf.PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .Allow(intf.Allow)
    );

    bind pmp pmp_sva #(.ENTRIES(ENTRIES)) PmpSva (.*);
    assign intf.Winner = DUT.PmpSva.Winner;
    assign intf.Partial = DUT.PmpSva.Partial;
    assign intf.MidOutside = DUT.PmpSva.MidOutside;

    // Starts the PMP test.
    initial
    begin
        uvm_config_db #(virtual pmp_interface)::set(null, "", "INTF", intf);
        run_test("pmp_test");
    end

endmodule

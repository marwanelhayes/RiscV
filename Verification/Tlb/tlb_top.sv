// =============================================================================
// tlb_top.sv
// -----------------------------------------------------------------------------
// TLB top-level testbench module for UVM verification.
// =============================================================================
module tlb_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import tlb_item_pkg::*;
    import tlb_test_pkg::*;

    bit clk;

    localparam CLK_PERIOD = 10;

    tlb_interface intf (clk);

    tlb #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ENTRIES(TLB_ENTRIES)) DUT
    (
    .clk(clk),
    .rst(intf.rst),
    .VAddr(FINAL_DATA_WIDTH'(intf.VAddr)),
    .IsFetch(intf.IsFetch),
    .IsStore(intf.IsStore),
    .Mode(intf.Mode),
    .Sum(intf.Sum),
    .Mxr(intf.Mxr),
    .TLBHit(intf.TLBHit),
    .PAddr(intf.PAddr),
    .PageFault(intf.PageFault),
    .RefillEn(intf.RefillEn),
    .RefillVPN(intf.RefillVPN),
    .RefillPPN(intf.RefillPPN),
    .RefillMega(intf.RefillMega),
    .RefillFlags(intf.RefillFlags),
    .FlushAll(intf.FlushAll)
    );

    // Coverage-only view of the hit entry
    assign intf.HitIdx   = DUT.HitIdx;
    assign intf.HitFlags = DUT.HitFlags;
    assign intf.HitMega  = DUT.Mega[DUT.HitIdx];

    // Timing assertions (Verification/Tlb/tlb_sva.sv)
    bind tlb tlb_sva #(.ENTRIES(ENTRIES)) TlbSva (.*);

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
        string test_name;
        uvm_cmdline_processor clp;

        test_name = "tlb_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "tlb_test")
                test_name = "tlb_test";
        end

        uvm_config_db #(virtual tlb_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

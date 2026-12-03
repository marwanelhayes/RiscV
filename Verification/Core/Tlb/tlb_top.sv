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

    tlb #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ENTRIES(TLB_ENTRIES),
        .VPN_W(MMU_VPN_W), .VPN_IDX_W(MMU_IDX_W), .PPN_W(MMU_PPN_W), .ASID_W(MMU_ASID_W)) DUT
    (
    .clk(clk),
    .rst(intf.rst),
    .VAddr(intf.VAddr),
    .IsFetch(intf.IsFetch),
    .IsStore(intf.IsStore),
    .Mode(intf.Mode),
    .Sum(intf.Sum),
    .Mxr(intf.Mxr),
    .SatpMode(intf.SatpMode),
    .SatpAsid(intf.SatpAsid),
    .TLBHit(intf.TLBHit),
    .PAddr(intf.PAddr),
    .PageFault(intf.PageFault),
    .VAFault(intf.VAFault),
    .RefillEn(intf.RefillEn),
    .RefillVPN(intf.RefillVPN),
    .RefillPPN(intf.RefillPPN),
    .RefillLevel(intf.RefillLevel),
    .RefillFlags(intf.RefillFlags),
    .RefillAsid(intf.RefillAsid),
    .FlushEn(intf.FlushEn),
    .FlushAnyVA(intf.FlushAnyVA),
    .FlushAnyAsid(intf.FlushAnyAsid),
    .FlushVPN(intf.FlushVA[MMU_VPN_W+11:12]),
    .FlushAsid(intf.FlushAsid)
    );

    // Coverage-only view of the DUT (never compared)
    assign intf.HitIdx   = DUT.HitIdx;
    assign intf.HitFlags = DUT.HitFlags;
    assign intf.HitLevel = DUT.Level[DUT.HitIdx];

    // Class of the lowest valid entry whose VPN matches the lookup, ASID aside, and what the flush did
    // to each kind of entry. Mask rule restated here from Priv §12.3.2 step 10.
    always_comb
    begin
        intf.VpnClass   = '0;
        intf.VpnLevel   = '0;
        intf.FlushHitG  = 1'b0;
        intf.FlushMissG = 1'b0;
        intf.FlushHitN  = 1'b0;
        intf.FlushMissN = 1'b0;
        for (int i = TLB_ENTRIES-1; i >= 0; i--)
        begin
            if (DUT.Valid[i] && (((DUT.VPN[i] ^ intf.VAddr[MMU_VPN_W+11:12]) &
                ~((MMU_VPN_W'(1) << (int'(DUT.Level[i]) * MMU_IDX_W)) - MMU_VPN_W'(1))) == '0))
            begin
                intf.VpnLevel = DUT.Level[i];
                if (DUT.Global[i])
                    intf.VpnClass = 2'd1;
                else if (DUT.Asid[i] == intf.SatpAsid)
                    intf.VpnClass = 2'd2;
                else
                    intf.VpnClass = 2'd3;
            end
            if (intf.FlushEn && DUT.Valid[i])
            begin
                if (DUT.Global[i])
                begin
                    intf.FlushHitG  = intf.FlushHitG  || DUT.FlushHit[i];
                    intf.FlushMissG = intf.FlushMissG || !DUT.FlushHit[i];
                end
                else
                begin
                    intf.FlushHitN  = intf.FlushHitN  || DUT.FlushHit[i];
                    intf.FlushMissN = intf.FlushMissN || !DUT.FlushHit[i];
                end
            end
        end
    end

    // Timing assertions (Verification/Core/Tlb/tlb_sva.sv)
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

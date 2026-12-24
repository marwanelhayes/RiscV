// Used by the simulator as the top-level testbench.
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

    for (genvar DEPTH = 4; DEPTH <= 16; DEPTH = DEPTH * 4)
    begin:gen_depth
        logic Hit;

        tlb #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ENTRIES(DEPTH),
            .VPN_W(MMU_VPN_W), .VPN_IDX_W(MMU_IDX_W), .PPN_W(MMU_PPN_W), .ASID_W(MMU_ASID_W)) Shadow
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
        .TLBHit(Hit),
        .PAddr(),
        .PageFault(),
        .VAFault(),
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

        if (DEPTH < TLB_ENTRIES)
        begin:gen_smaller
            // A smaller TLB never holds a translation the DUT has already dropped.
            a_subset: assert property (@(posedge clk) disable iff (intf.rst !== 1'b1) Hit |-> intf.TLBHit)
                else uvm_report_error("SVA_TLB", "a smaller TLB hit where the DUT missed");
            // Cover: the smaller TLB has evicted an entry the DUT still holds.
            a_subset_cover: cover property (@(posedge clk) disable iff (intf.rst !== 1'b1) intf.TLBHit && !Hit);
        end:gen_smaller
        else
        begin:gen_larger
            // A larger TLB holds every translation the DUT holds.
            a_superset: assert property (@(posedge clk) disable iff (intf.rst !== 1'b1) intf.TLBHit |-> Hit)
                else uvm_report_error("SVA_TLB", "a larger TLB missed where the DUT hit");
            // Cover: the larger TLB still holds an entry the DUT has evicted.
            a_superset_cover: cover property (@(posedge clk) disable iff (intf.rst !== 1'b1) Hit && !intf.TLBHit);
        end:gen_larger
    end:gen_depth

    assign intf.HitIdx   = DUT.HitIdx;
    assign intf.HitFlags = DUT.HitFlags;
    assign intf.HitLevel = DUT.Level[DUT.HitIdx];

    // Computes the class and level of the lowest valid entry whose VPN matches the lookup, and the flush outcome.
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

    bind tlb tlb_sva #(.ENTRIES(ENTRIES)) TlbSva (.*);

    // Generates the clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Selects the test named by +UVM_TESTNAME and starts it.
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

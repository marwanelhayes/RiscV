// =============================================================================
// ptw_top.sv
// -----------------------------------------------------------------------------
// PTW top-level testbench module for UVM verification.
// =============================================================================
module ptw_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import ptw_test_pkg::*;

    bit clk;

    ptw_interface intf (clk);

    ptw #(.DATA_WIDTH(FINAL_DATA_WIDTH), .VPN_W(MMU_VPN_W), .VPN_IDX_W(MMU_IDX_W), .PPN_W(MMU_PPN_W),
        .ASID_W(MMU_ASID_W), .PTE_OFF_W(MMU_PTE_OFF_W)) DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .ReqI(intf.ReqI),
        .ReqD(intf.ReqD),
        .VAddrI(intf.VAddrI),
        .VAddrD(intf.VAddrD),
        .SatpMode(intf.SatpMode),
        .SatpPpn(intf.SatpPpn),
        .SatpAsid(intf.SatpAsid),
        .PtwReadEn(intf.PtwReadEn),
        .PtwAddr(intf.PtwAddr),
        .PtwAddrFault(intf.PtwAddrFault),
        .PtwReadDone(intf.PtwReadDone),
        .PtwReadData(intf.PtwReadData),
        .RefillI(intf.RefillI),
        .RefillD(intf.RefillD),
        .RefillVPN(intf.RefillVPN),
        .RefillPPN(intf.RefillPPN),
        .RefillLevel(intf.RefillLevel),
        .RefillFlags(intf.RefillFlags),
        .RefillAsid(intf.RefillAsid),
        .FaultI(intf.FaultI),
        .FaultAccI(intf.FaultAccI),
        .FaultD(intf.FaultD),
        .FaultAccD(intf.FaultAccD),
        .FaultClearI(intf.FaultClearI),
        .FaultClearD(intf.FaultClearD),
        .PTWBusy(intf.PTWBusy)
    );

    // Timing assertions (Verification/Core/<unit>/<unit>_sva.sv)
    bind ptw ptw_sva PtwSva (.*);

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

        test_name = "ptw_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "ptw_test")
                test_name = "ptw_test";
        end

        uvm_config_db #(virtual ptw_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

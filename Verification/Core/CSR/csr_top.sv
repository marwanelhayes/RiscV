// =============================================================================
// csr_top.sv
// -----------------------------------------------------------------------------
// CSR top-level testbench module for UVM verification.
// =============================================================================
module csr_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import csr_test_pkg::*;
    import shared_pkg::*;

    bit clk;

    csr_interface intf (clk);

    csr_file #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .PMP_COUNT(PMP_ENTRIES), .PMPADDR_W(PMP_ADDR_W), .ASID_W(MMU_ASID_W), .PPN_W(MMU_PPN_W)) DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .CsrOperation(intf.CsrOperation),
        .Rs(intf.Rs),
        .ExcValid(intf.ExcValid),
        .ExcCause(intf.ExcCause),
        .mret(intf.mret),
        .sret(intf.sret),
        .PC(intf.PC),
        .Address(intf.Address),
        .CsrAccess(intf.CsrAccess),
        .CsrIn(intf.CsrIn),
        .Commit(intf.Commit),
        .Wfi(intf.Wfi),
        .SfenceVma(intf.SfenceVma),
        .SfenceAsid(intf.SfenceAsid),
        .FpRegWrite(intf.FpRegWrite),
        .FpFlags(intf.FpFlags),
        .MTime(intf.MTime),
        .TimerInterrupt(intf.TimerInterrupt),
        .ExternalInterrupt(intf.ExternalInterrupt),
        .SoftwareInterrupt(intf.SoftwareInterrupt),
        .SExternalInterrupt(intf.SExternalInterrupt),
        .CsrIndex(intf.CsrIndex),
        .CsrOutPC(intf.CsrOutPC),
        .CsrOut(intf.CsrOut),
        .TrapIsSet(intf.TrapIsSet),
        .TrapTaken(intf.TrapTaken),
        .InterruptPending(intf.InterruptPending),
        .RoundingMode(intf.RoundingMode),
        .PrivMode(intf.PrivMode),
        .DataMode(intf.DataMode),
        .PmpCfg(),
        .PmpAddr(),
        .SatpMode(intf.SatpMode),
        .SatpAsid(intf.SatpAsid),
        .SatpPpn(intf.SatpPpn),
        .MStatusSUM(intf.MStatusSUM),
        .MStatusMXR(intf.MStatusMXR),
        .TLBFlush(intf.TLBFlush),
        .TLBFlushAnyVA(intf.TLBFlushAnyVA),
        .TLBFlushAnyAsid(intf.TLBFlushAnyAsid),
        .WfiStall(intf.WfiStall),
        .FsOff(intf.FsOff)
    );

    // Timing assertions (Verification/Core/<unit>/<unit>_sva.sv)
    bind csr_file csr_sva CsrSva (.*);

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

        test_name = "csr_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "csr_test")
                test_name = "csr_test";
        end

        uvm_config_db #(virtual csr_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

// =============================================================================
// execute_top.sv
// -----------------------------------------------------------------------------
// Execute stage top-level testbench module for UVM verification.
// =============================================================================
module execute_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import execute_test_pkg::*;
    import shared_pkg::*;

    bit clk;
    logic DivWaitE;                   // Divide in EX, result not ready (DUT output)

    execute_interface intf (clk);

    execute_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH), .STAGES(FINAL_FPU_STAGES), .PRECISION(FINAL_PRECISION),
        .PMP_COUNT(PMP_ENTRIES), .PMPADDR_W(PMP_ADDR_W), .ASID_W(MMU_ASID_W), .PPN_W(MMU_PPN_W), .VPN_W(MMU_VPN_W)) DUT 
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .ValidE(intf.ValidE),
        .FetchExcE(intf.FetchExcE),
        .FetchExcCauseE(intf.FetchExcCauseE),
        .FetchExcHiE(intf.FetchExcHiE),
        .IsCompressedE(intf.IsCompressedE),
        .DataExcM(intf.DataExcM),
        .DataExcCauseM(intf.DataExcCauseM),
        .DataTvalM(intf.DataTvalM),
        .RD1E(intf.RD1E),
        .RD2E(intf.RD2E),
        .SignImmE(intf.SignImmE),
        .PCPlus4E(intf.PCPlus4E),
        .PCBranchE(intf.PCBranchE),
        .ALUControlE(intf.ALUControlE),
        .funct3E(intf.funct3E),
        .BranchE(intf.BranchE),
        .JumpE(intf.JumpE),
        .JalrE(intf.JalrE),
        .AuipcE(intf.AuipcE),
        .WordOpE(intf.WordOpE),
        .AmoE(intf.AmoE),
        .AmoOpE(intf.AmoOpE),
        .ForwardAE(intf.ForwardAE),
        .ForwardBE(intf.ForwardBE),
        .Rs1E(intf.Rs1E),
        .RdE(intf.RdE),
        .RegWriteE(intf.RegWriteE),
        .CsrAccessE(intf.CsrAccessE),
        .CsrOperationE(intf.CsrOperationE),
        .CsrIndexE(intf.CsrIndexE),
        .SelectorE(intf.SelectorE),
        .ALUSrcE(intf.ALUSrcE),
        .MemWriteE(intf.MemWriteE),
        .MemReadE(intf.MemReadE),
        .MRetE(intf.MRetE),
        .SRetE(intf.SRetE),
        .FenceIE(1'b0),
        .WfiE(intf.WfiE),
        .SFenceVmaE(intf.SFenceVmaE),
        .EcallE(intf.EcallE),
        .EbreakE(intf.EbreakE),
        .IllegaleInstructionE(intf.IllegaleInstructionE),
        .RdFE(intf.RdFE),
        .RD1FE(intf.RD1FE),
        .RD2FE(intf.RD2FE),
        .FPUControlE(intf.FPUControlE),
        .RoundModeE(intf.RoundModeE),
        .FPURegWriteE(intf.FPURegWriteE),
        .FPUValidE(intf.FPUValidE),
        .MoveOperationE(intf.MoveOperationE),
        .ForwardFloatingAE(intf.ForwardFloatingAE),
        .ForwardFloatingBE(intf.ForwardFloatingBE),
        .ForwardFloatingCE(intf.ForwardFloatingCE),
        .RD3FE(intf.RD3FE),
        .FpLoadE(intf.FpLoadE),
        .FpStoreE(intf.FpStoreE),
        .Rs1FE(intf.Rs1FE),
        .Rs2FE(intf.Rs2FE),
        .ResultW(intf.ResultW),
        .FPUOutW(intf.FPUOutW),
        .TimerInterrupt(intf.TimerInterrupt),
        .ExternalInterrupt(intf.ExternalInterrupt),
        .SoftwareInterrupt(intf.SoftwareInterrupt),
        .SExternalInterrupt(intf.SExternalInterrupt),
        .MTime(intf.MTime),
        .StallE(intf.StallE),
        .StallM(intf.StallM),
        .FlushM(intf.FlushM),
        .ValidM(intf.ValidM),
        .FenceIM(),
        .FenceIStartE(),
        .ALUOutM(intf.ALUOutM),
        .WriteDataM(intf.WriteDataM),
        .RdM(intf.RdM),
        .PCSrcE(intf.PCSrcE),
        .PCTargetE(intf.PCTargetE),
        .RegWriteM(intf.RegWriteM),
        .PCPlus4M(intf.PCPlus4M),
        .IsCompressedM(intf.IsCompressedM),
        .SelectorM(intf.SelectorM),
        .funct3M(intf.funct3M),
        .CsrOutM(intf.CsrOutM),
        .MemWriteM(intf.MemWriteM),
        .MemReadM(intf.MemReadM),
        .AmoM(intf.AmoM),
        .AmoOpM(intf.AmoOpM),
        .TrapIsSet(intf.TrapIsSet),
        .TrapTakenM(intf.TrapTakenM),
        .TrapPendingM(intf.TrapPendingM),
        .SerializeM(intf.SerializeM),
        .CsrOutPC(intf.CsrOutPC),
        .RdFM(intf.RdFM),
        .FpFlagsM(intf.FpFlagsM),
        .FpLoadM(intf.FpLoadM),
        .FsOff(intf.FsOff),
        .Frm(intf.Frm),
        .FPUOutM(intf.FPUOutM),
        .FPURegWriteM(intf.FPURegWriteM),
        .MoveOperationM(intf.MoveOperationM),
        .FPUBusyE(intf.FPUBusyE),
        .FPUDoneE(intf.FPUDoneE),
        .DivWaitE(DivWaitE),
        .PrivMode(),
        .DataMode(),
        .SatpMode(intf.SatpMode),
        .SatpAsid(intf.SatpAsid),
        .SatpPpn(intf.SatpPpn),
        .MStatusSUM(intf.MStatusSUM),
        .MStatusMXR(intf.MStatusMXR),
        .TLBFlush(intf.TLBFlush),
        .TLBFlushAnyVA(intf.TLBFlushAnyVA),
        .TLBFlushAnyAsid(intf.TLBFlushAnyAsid),
        .TLBFlushVPN(intf.TLBFlushVPN),
        .TLBFlushAsid(intf.TLBFlushAsid),
        .PmpCfg(),
        .PmpAddr(),
        .WfiStallE(intf.WfiStallE)
    );

    // ── Hazard-unit contract for a stand-alone EX stage ──────────────────────
    // A cache freeze (MemStallBit) holds EX and EX/MEM; an FP instruction or a
    // divide holds EX until its unit is done, and WfiStallE holds the
    // instruction after a WFI; each leaves a bubble in EX/MEM. An M redirect
    // squashes the younger EX instruction.
    logic ExWait;
    always_comb
    begin
        ExWait      = (intf.FPUValidE && intf.ValidE && !intf.FPUDoneE) || DivWaitE || intf.WfiStallE;
        intf.StallE = intf.MemStallBit || ExWait;
        intf.StallM = intf.MemStallBit;
        intf.FlushM = intf.TrapIsSet || intf.SerializeM || (ExWait && !intf.MemStallBit);
    end

    // Passive FPU and CSR sub-env taps (bound here, not inside the RTL).
    bind DUT.FPU flp_wr FPU_bind
    (
        .*
    );

    bind DUT.CSR csr_wr CSR_bind
    (
        .*
    );

    // Timing assertions (Verification/Core/<unit>/<unit>_sva.sv)
    bind execute_stage execute_sva ExecuteSva (.FpuIssue(FPU.valid), .DivIssue(DIVIDER.start), .*);
    bind risc_fpu fpu_sva #(.WIDTH(WIDTH)) FpuSva (.*);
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

        test_name = "execute_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "execute_test")
                test_name = "execute_test";
        end

        uvm_config_db #(virtual execute_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

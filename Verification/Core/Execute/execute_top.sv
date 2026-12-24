// Used by sim_execute.do as the simulation top.
module execute_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import execute_test_pkg::*;
    import shared_pkg::*;
    import pipe_pkg::*;

    bit clk;
    logic DivWaitE;
    idex_t IdExE;
    exmem_t ExMemM;

    execute_interface intf (clk);

    execute_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .STAGES(FINAL_FPU_STAGES),
        .PMP_COUNT(PMP_ENTRIES), .PMPADDR_W(PMP_ADDR_W), .ASID_W(MMU_ASID_W), .PPN_W(MMU_PPN_W), .VPN_W(MMU_VPN_W)) DUT 
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .IdExE(IdExE),
        .DataExcM(intf.DataExcM),
        .DataExcCauseM(intf.DataExcCauseM),
        .DataTvalM(intf.DataTvalM),
        .ForwardAE(intf.ForwardAE),
        .ForwardBE(intf.ForwardBE),
        .ForwardFloatingAE(intf.ForwardFloatingAE),
        .ForwardFloatingBE(intf.ForwardFloatingBE),
        .ForwardFloatingCE(intf.ForwardFloatingCE),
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
        .ExMemM(ExMemM),
        .FenceIStartE(),
        .PCSrcE(intf.PCSrcE),
        .PCTargetE(intf.PCTargetE),
        .CsrOutM(intf.CsrOutM),
        .TrapIsSet(intf.TrapIsSet),
        .TrapTakenM(intf.TrapTakenM),
        .TrapPendingM(intf.TrapPendingM),
        .SerializeM(intf.SerializeM),
        .CsrOutPC(intf.CsrOutPC),
        .FsOff(intf.FsOff),
        .Frm(intf.Frm),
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
        .PmpNapotMask(),
        .WfiStallE(intf.WfiStallE)
    );

    // Packs the interface ID/EX signals into the idex_t input of the DUT, with unused members at their reset value.
    always_comb
    begin
        IdExE                      = IDEX_RESET;
        IdExE.ValidE               = intf.ValidE;
        IdExE.FetchExcE            = intf.FetchExcE;
        IdExE.FetchExcCauseE       = intf.FetchExcCauseE;
        IdExE.FetchExcHiE          = intf.FetchExcHiE;
        IdExE.IsCompressedE        = intf.IsCompressedE;
        IdExE.Rs1E                 = intf.Rs1E;
        IdExE.RdE                  = intf.RdE;
        IdExE.ALUControlE          = intf.ALUControlE;
        IdExE.RD1E                 = intf.RD1E;
        IdExE.RD2E                 = intf.RD2E;
        IdExE.SignImmE             = intf.SignImmE;
        IdExE.PCBranchE            = intf.PCBranchE;
        IdExE.funct3E              = intf.funct3E;
        IdExE.RegWriteE            = intf.RegWriteE;
        IdExE.SelectorE            = intf.SelectorE;
        IdExE.MemWriteE            = intf.MemWriteE;
        IdExE.MemReadE             = intf.MemReadE;
        IdExE.BranchE              = intf.BranchE;
        IdExE.ALUSrcE              = intf.ALUSrcE;
        IdExE.AuipcE               = intf.AuipcE;
        IdExE.WordOpE              = intf.WordOpE;
        IdExE.AmoE                 = intf.AmoE;
        IdExE.AmoOpE               = intf.AmoOpE;
        IdExE.JumpE                = intf.JumpE;
        IdExE.JalrE                = intf.JalrE;
        IdExE.CsrOperationE        = intf.CsrOperationE;
        IdExE.CsrAccessE           = intf.CsrAccessE;
        IdExE.CsrIndexE            = intf.CsrIndexE;
        IdExE.PCPlus4E             = intf.PCPlus4E;
        IdExE.MRetE                = intf.MRetE;
        IdExE.SRetE                = intf.SRetE;
        IdExE.WfiE                 = intf.WfiE;
        IdExE.FenceIE              = intf.FenceIE;
        IdExE.SFenceVmaE           = intf.SFenceVmaE;
        IdExE.EcallE               = intf.EcallE;
        IdExE.EbreakE              = intf.EbreakE;
        IdExE.IllegaleInstructionE = intf.IllegaleInstructionE;
        IdExE.RdFE                 = intf.RdFE;
        IdExE.RD1FE                = intf.RD1FE;
        IdExE.RD2FE                = intf.RD2FE;
        IdExE.RD3FE                = intf.RD3FE;
        IdExE.FpLoadE              = intf.FpLoadE;
        IdExE.FpStoreE             = intf.FpStoreE;
        IdExE.FPUControlE          = intf.FPUControlE;
        IdExE.FmtE                 = intf.FmtE;
        IdExE.RoundModeE           = intf.RoundModeE;
        IdExE.MoveOperationE       = intf.MoveOperationE;
        IdExE.FPURegWriteE         = intf.FPURegWriteE;
        IdExE.Rs1FE                = intf.Rs1FE;
        IdExE.Rs2FE                = intf.Rs2FE;
        IdExE.FPUValidE            = intf.FPUValidE;
    end

    // Copies the EX/MEM struct members of the DUT back to the interface signals.
    always_comb
    begin
        intf.ValidM          = ExMemM.ValidM;
        intf.RegWriteM       = ExMemM.RegWriteM;
        intf.SelectorM       = ExMemM.SelectorM;
        intf.MemWriteM       = ExMemM.MemWriteM;
        intf.MemReadM        = ExMemM.MemReadM;
        intf.AmoM            = ExMemM.AmoM;
        intf.AmoOpM          = ExMemM.AmoOpM;
        intf.ALUOutM         = ExMemM.ALUOutM;
        intf.WriteDataM      = ExMemM.WriteDataM;
        intf.RdM             = ExMemM.RdM;
        intf.funct3M         = ExMemM.funct3M;
        intf.PCPlus4M        = ExMemM.PCPlus4M;
        intf.IsCompressedM   = ExMemM.IsCompressedM;
        intf.FpLoadM         = ExMemM.FpLoadM;
        intf.FpStoreDataM    = ExMemM.FpStoreDataM;
        intf.FpFlagsM        = ExMemM.FpFlagsM;
        intf.RdFM            = ExMemM.RdFM;
        intf.FPUOutM         = ExMemM.FPUOutM;
        intf.FPURegWriteM    = ExMemM.FPURegWriteM;
        intf.MoveOperationM  = ExMemM.MoveOperationM;
    end

    logic ExWait;
    // Derives the EX stall and MEM flush signals from the FPU, divider, WFI and memory stall inputs.
    always_comb
    begin
        ExWait      = (intf.FPUValidE && intf.ValidE && !intf.FPUDoneE) || DivWaitE || intf.WfiStallE;
        intf.StallE = intf.MemStallBit || ExWait;
        intf.StallM = intf.MemStallBit;
        intf.FlushM = intf.TrapIsSet || intf.SerializeM || (ExWait && !intf.MemStallBit);
    end

    bind DUT.FPU flp_wr FPU_bind
    (
        .*
    );

    bind DUT.CSR csr_wr CSR_bind
    (
        .*
    );

    bind execute_stage execute_sva ExecuteSva
    (
        .ValidE(IdExE.ValidE),
        .RdE(IdExE.RdE),
        .RegWriteE(IdExE.RegWriteE),
        .MemWriteE(IdExE.MemWriteE),
        .MemReadE(IdExE.MemReadE),
        .AmoE(IdExE.AmoE),
        .IllegaleInstructionE(IdExE.IllegaleInstructionE),
        .FpLoadE(IdExE.FpLoadE),
        .FpStoreE(IdExE.FpStoreE),
        .FetchExcE(IdExE.FetchExcE),
        .AmoOpE(IdExE.AmoOpE),
        .funct3E(IdExE.funct3E),
        .ValidM(ExMemM.ValidM),
        .RdM(ExMemM.RdM),
        .RegWriteM(ExMemM.RegWriteM),
        .MemWriteM(ExMemM.MemWriteM),
        .MemReadM(ExMemM.MemReadM),
        .FPURegWriteM(ExMemM.FPURegWriteM),
        .ALUOutM(ExMemM.ALUOutM),
        .AmoM(ExMemM.AmoM),
        .AmoOpM(ExMemM.AmoOpM),
        .FpuIssue(FPU.valid),
        .DivIssue(DIVIDER.start),
        .*
    );
    bind risc_fpu fpu_sva #(.WIDTH(WIDTH)) FpuSva (.*);
    bind csr_file csr_sva CsrSva (.*);

    // Generates the clock by toggling clk every half CLK_PERIOD.
    initial 
    begin
        clk = 0;
        forever 
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Publishes the interface to the UVM config database and starts the test named by +UVM_TESTNAME.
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

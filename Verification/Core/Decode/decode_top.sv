// =============================================================================
// decode_top.sv
// -----------------------------------------------------------------------------
// Decode stage testbench top: decode_stage DUT, decode_interface, timing
// assertions, and run_test(decode_test).
// =============================================================================
module decode_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import decode_test_pkg::*;

    bit clk;

    decode_interface intf (clk);

    decode_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH),.ADDR_WIDTH(FINAL_ADDR_WIDTH),.ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH),.FLP_WIDTH(FINAL_FLP_WIDTH),.INSTR_W(INSTR_WIDTH),.REG_ADDR_W(REG_ADDR_WIDTH)) DUT 
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .PCPlus4D(intf.PCPlus4D),
        .InstructionD(intf.InstructionD),
        .ValidD(intf.ValidD),
        .FetchExcD(intf.FetchExcD),
        .FetchExcCauseD(intf.FetchExcCauseD),
        .IsCompressedD(intf.IsCompressedD),
        .FetchExcHiD(intf.FetchExcHiD),
        .RdW(intf.RdW),
        .RegWriteW(intf.RegWriteW),
        .ResultW(intf.ResultW),
        .RdFW(intf.RdFW),
        .FPUOutW(intf.FPUOutW),
        .FPURegWriteW(intf.FPURegWriteW),
        .Frm(intf.Frm),
        .FsOff(intf.FsOff),
        .FlushE(intf.FlushE),
        .StallE(intf.StallE),
        .Rs1E(intf.Rs1E),
        .Rs2E(intf.Rs2E),
        .Rs1D(intf.Rs1D),
        .Rs2D(intf.Rs2D),
        .RdE(intf.RdE),
        .RD1E(intf.RD1E),
        .RD2E(intf.RD2E),
        .ValidE(intf.ValidE),
        .FetchExcE(intf.FetchExcE),
        .FetchExcCauseE(intf.FetchExcCauseE),
        .IsCompressedE(intf.IsCompressedE),
        .FetchExcHiE(intf.FetchExcHiE),
        .JumpE(intf.JumpE),
        .JalrE(intf.JalrE),
        .ALUControlE(intf.ALUControlE),
        .SignImmE(intf.SignImmE),
        .PCBranchE(intf.PCBranchE),
        .RegWriteE(intf.RegWriteE),
        .SelectorE(intf.SelectorE),
        .MemWriteE(intf.MemWriteE),
        .MemReadE(intf.MemReadE),
        .BranchE(intf.BranchE),
        .ALUSrcE(intf.ALUSrcE),
        .AuipcE(intf.AuipcE),
        .WordOpE(intf.WordOpE),
        .AmoE(intf.AmoE),
        .AmoOpE(intf.AmoOpE),
        .CsrOperationE(intf.CsrOperationE),
        .CsrIndexE(intf.CsrIndexE),
        .CsrAccessE(intf.CsrAccessE),
        .EcallE(intf.EcallE),
        .EbreakE(intf.EbreakE),
        .MRetE(intf.MRetE),
        .SRetE(intf.SRetE),
        .WfiE(intf.WfiE),
        .SFenceVmaE(intf.SFenceVmaE),
        .FenceIE(),
        .IllegaleInstructionE(intf.IllegaleInstructionE),
        .funct3E(intf.funct3E),
        .PCPlus4E(intf.PCPlus4E),
        .RdFE(intf.RdFE),
        .RD1FE(intf.RD1FE),
        .RD2FE(intf.RD2FE),
        .FPUControlE(intf.FPUControlE),
        .RoundModeE(intf.RoundModeE),
        .FPURegWriteE(intf.FPURegWriteE),
        .MoveOperationE(intf.MoveOperationE),
        .Rs1FE(intf.Rs1FE),
        .Rs2FE(intf.Rs2FE),
        .FPUValidE(intf.FPUValidE),
        .Rs1FD(intf.Rs1FD),
        .Rs2FD(intf.Rs2FD),
        .Rs3FD(intf.Rs3FD),
        .Rs3FE(intf.Rs3FE),
        .RD3FE(intf.RD3FE),
        .FpReadsD(intf.FpReadsD),
        .FpLoadE(intf.FpLoadE),
        .FpStoreE(intf.FpStoreE)
    );

    // Timing assertions (Verification/Core/<unit>/<unit>_sva.sv)
    bind decode_stage decode_sva DecodeSva (.*);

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

        test_name = "decode_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "decode_test")
                test_name = "decode_test";
        end

        uvm_config_db #(virtual decode_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

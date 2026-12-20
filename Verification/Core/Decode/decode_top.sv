// Used by sim_decode.do as the simulation top.
module decode_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import pipe_pkg::*;
    import decode_test_pkg::*;

    bit clk;

    decode_interface intf (clk);

    ifid_t IfIdD;
    idex_t IdExE;

    // Packs the interface IF/ID signals into the IF/ID register input of the decode stage.
    always_comb
    begin
        IfIdD.PCPlus4D       = intf.PCPlus4D;
        IfIdD.InstructionD   = intf.InstructionD;
        IfIdD.ValidD         = intf.ValidD;
        IfIdD.FetchExcD      = intf.FetchExcD;
        IfIdD.FetchExcCauseD = intf.FetchExcCauseD;
        IfIdD.IsCompressedD  = intf.IsCompressedD;
        IfIdD.FetchExcHiD    = intf.FetchExcHiD;
    end

    // Copies the ID/EX register members onto the interface signals the monitor samples.
    always_comb
    begin
        intf.Rs1E                 = IdExE.Rs1E;
        intf.Rs2E                 = IdExE.Rs2E;
        intf.RdE                  = IdExE.RdE;
        intf.RD1E                 = IdExE.RD1E;
        intf.RD2E                 = IdExE.RD2E;
        intf.ValidE               = IdExE.ValidE;
        intf.FetchExcE            = IdExE.FetchExcE;
        intf.FetchExcCauseE       = IdExE.FetchExcCauseE;
        intf.IsCompressedE        = IdExE.IsCompressedE;
        intf.FetchExcHiE          = IdExE.FetchExcHiE;
        intf.JumpE                = IdExE.JumpE;
        intf.JalrE                = IdExE.JalrE;
        intf.ALUControlE          = IdExE.ALUControlE;
        intf.SignImmE             = IdExE.SignImmE;
        intf.PCBranchE            = IdExE.PCBranchE;
        intf.RegWriteE            = IdExE.RegWriteE;
        intf.SelectorE            = IdExE.SelectorE;
        intf.MemWriteE            = IdExE.MemWriteE;
        intf.MemReadE             = IdExE.MemReadE;
        intf.BranchE              = IdExE.BranchE;
        intf.ALUSrcE              = IdExE.ALUSrcE;
        intf.AuipcE               = IdExE.AuipcE;
        intf.WordOpE              = IdExE.WordOpE;
        intf.AmoE                 = IdExE.AmoE;
        intf.AmoOpE               = IdExE.AmoOpE;
        intf.CsrOperationE        = IdExE.CsrOperationE;
        intf.CsrIndexE            = IdExE.CsrIndexE;
        intf.CsrAccessE           = IdExE.CsrAccessE;
        intf.EcallE               = IdExE.EcallE;
        intf.EbreakE              = IdExE.EbreakE;
        intf.MRetE                = IdExE.MRetE;
        intf.SRetE                = IdExE.SRetE;
        intf.WfiE                 = IdExE.WfiE;
        intf.SFenceVmaE           = IdExE.SFenceVmaE;
        intf.IllegaleInstructionE = IdExE.IllegaleInstructionE;
        intf.funct3E              = IdExE.funct3E;
        intf.PCPlus4E             = IdExE.PCPlus4E;
        intf.RdFE                 = IdExE.RdFE;
        intf.RD1FE                = IdExE.RD1FE;
        intf.RD2FE                = IdExE.RD2FE;
        intf.FPUControlE          = IdExE.FPUControlE;
        intf.FmtE                 = IdExE.FmtE;
        intf.RoundModeE           = IdExE.RoundModeE;
        intf.FPURegWriteE         = IdExE.FPURegWriteE;
        intf.MoveOperationE       = IdExE.MoveOperationE;
        intf.Rs1FE                = IdExE.Rs1FE;
        intf.Rs2FE                = IdExE.Rs2FE;
        intf.FPUValidE            = IdExE.FPUValidE;
        intf.Rs3FE                = IdExE.Rs3FE;
        intf.RD3FE                = IdExE.RD3FE;
        intf.FpLoadE              = IdExE.FpLoadE;
        intf.FpStoreE             = IdExE.FpStoreE;
    end

    decode_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH),.ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH),.FLP_WIDTH(FINAL_FLP_WIDTH),.REG_ADDR_W(REG_ADDR_WIDTH)) DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .IfIdD(IfIdD),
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
        .Rs1D(intf.Rs1D),
        .Rs2D(intf.Rs2D),
        .IdExE(IdExE),
        .Rs1FD(intf.Rs1FD),
        .Rs2FD(intf.Rs2FD),
        .Rs3FD(intf.Rs3FD),
        .FpReadsD(intf.FpReadsD)
    );

    bind decode_stage decode_sva DecodeSva (.*);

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

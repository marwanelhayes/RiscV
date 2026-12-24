// Used by the simulator as the top-level testbench.
module writeback_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import pipe_pkg::*;
    import writeback_item_pkg::*;
    import writeback_test_pkg::*;

    bit clk;

    writeback_interface intf (clk);

    memwb_t MemWbW;
    // Builds the MEM/WB register from the interface signals.
    always_comb
    begin
        MemWbW           = MEMWB_RESET;
        MemWbW.ALUOutW   = intf.ALUOutW;
        MemWbW.ReadDataW = intf.ReadDataW;
        MemWbW.SelectorW = intf.SelectorW;
        MemWbW.CsrOutW   = intf.CsrOutW;
        MemWbW.PCPlus4W  = intf.PCPlus4W;
    end

    wb_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .RESET_VECTOR(WB_RESET_VECTOR)) DUT 
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .PCPlus4F(intf.PCPlus4F),
        .PCBranchE(intf.PCBranchE),
        .PCSrcE(intf.PCSrcE),
        .StallF(intf.StallF),
        .MemWbW(MemWbW),
        .TrapIsSet(intf.TrapIsSet),
        .CsrOutPC(intf.CsrOutPC),
        .ResultW(intf.ResultW),
        .PCF(intf.PCF)
    );

    bind wb_stage wb_sva WbSva (.*);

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

        test_name = "writeback_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "writeback_test")
                test_name = "writeback_test";
        end

        uvm_config_db #(virtual writeback_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

// Used by sim_fpu.do as the simulation top.
module flp_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import flp_test_pkg::*;
    import flp_ref_pkg::flp_ref_selftest;
    import shared_pkg::*;

    bit clk;

    flp_interface intf (clk);

    risc_fpu #(.PRECISION(FINAL_PRECISION), .STAGES(FINAL_FPU_STAGES), .DATA_WIDTH(FINAL_DATA_WIDTH)) DUT 
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .valid(intf.valid),
        .hold(intf.hold),
        .InA(intf.InA),
        .InB(intf.InB),
        .InC(intf.InC),
        .IntA(intf.IntA),
        .Fmt(intf.Fmt),
        .round_mode(intf.round_mode),
        .operation(intf.operation),
        .busy(intf.busy),
        .done(intf.done),
        .Result(intf.Result),
        .IntResult(intf.IntResult),
        .Fflags(intf.Fflags)
        );

    assign intf.Accept = intf.valid && !intf.busy;

    bind risc_fpu fpu_sva #(.WIDTH(WIDTH)) FpuSva (.*);
    bind flp_divsqrt flp_div_sva #(.FRAC_BITS(52)) FlpDivSva (
        .clk(clk), .rst(rst_n), .state_reg(state_reg), .DividerMantRes(Quotient[54:2]));

    // Generates the clock by toggling clk every half CLK_PERIOD.
    initial 
    begin
        clk = 0;
        forever 
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Checks the reference model against its own vectors, publishes the interface to the UVM config database and starts the test named by +UVM_TESTNAME.
    initial
    begin
        string test_name;
        uvm_cmdline_processor clp;

        flp_ref_selftest();
        test_name = "flp_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "flp_test")
                test_name = "flp_test";
        end

        uvm_config_db #(virtual flp_interface)::set(null,"","INTF",intf);
        run_test(test_name);
    end

endmodule

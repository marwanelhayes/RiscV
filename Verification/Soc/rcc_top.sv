// Used by the RCC simulation as the top-level testbench; binds rcc_sva to each rcc instance.
module rcc_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int NPULSE    = 30;
    localparam int MIN_CYCLES = 3000;
    localparam int NDUT      = 5;
    localparam int DIVS [NDUT] = '{1, 2, 3, 7, 8};

    bit   clk;
    logic rst;
    bit   Done;

    // Generates the free-running clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    logic PClks [NDUT];

    for (genvar i = 0; i < NDUT; i++)
    begin : g
        logic ARst, PRst;

        rcc #(.PCLK_DIV(DIVS[i])) Dut (.clk(clk), .rst(rst), .PClk(PClks[i]), .ARst(ARst), .PRst(PRst));
    end

    bind rcc rcc_sva #(.PCLK_DIV(PCLK_DIV)) RccSva (.*, .Done(rcc_top.Done));

    // Waits Ns time units, plus one unit if the wait ends on a clock edge (edges at multiples of CLK_PERIOD/2).
    task automatic WaitOffEdge(int Ns);
        #(Ns);
        if ($time % (CLK_PERIOD/2) == 0)
        begin
            #1;
        end
    endtask

    // For each divider, releases the reset and then asserts it again while that PClk is low.
    task automatic ResetLowPhase();
        for (int i = 0; i < NDUT; i++)
        begin
            rst = 1'b1;
            WaitOffEdge(CLK_PERIOD * 30);
            @(negedge PClks[i]);
            #1;
            rst = 1'b0;
            WaitOffEdge(CLK_PERIOD * 3);
        end
        `uvm_info("DIRECTED", "DIRECTED rcc_reset_low_phase", UVM_LOW)
    endtask

    // Releases the reset for 0 to 3 clk edges, asserts it again, then checks a full release.
    task automatic ResetInterrupted();
        for (int n = 0; n < 4; n++)
        begin
            @(negedge clk);
            #1;
            rst = 1'b1;
            #(CLK_PERIOD * n + 1);
            rst = 1'b0;
            #(CLK_PERIOD * 3);
            rst = 1'b1;
            WaitOffEdge(CLK_PERIOD * 30);
            rst = 1'b0;
            WaitOffEdge(CLK_PERIOD * 3);
        end
        `uvm_info("DIRECTED", "DIRECTED rcc_reset_interrupted", UVM_LOW)
    endtask

    // For each divider, releases the reset and then asserts it again while that PClk is high.
    task automatic ResetHighPhase();
        for (int i = 0; i < NDUT; i++)
        begin
            rst = 1'b1;
            WaitOffEdge(CLK_PERIOD * 30);
            @(posedge PClks[i]);
            #1;
            rst = 1'b0;
            #1;
            if (DIVS[i] > 1 && PClks[i] !== 1'b0)
            begin
                `uvm_error("RCC", $sformatf("PCLK_DIV=%0d PClk still high after rst fell", DIVS[i]))
            end
            WaitOffEdge(CLK_PERIOD * 3);
        end
        `uvm_info("DIRECTED", "DIRECTED rcc_reset_high_phase", UVM_LOW)
    endtask

    // Asserts the reset for 1 to 40 time units and for 1 to 30 clk cycles, with a full release after each pulse.
    task automatic ResetWidths();
        for (int n = 1; n <= 70; n++)
        begin
            rst = 1'b1;
            WaitOffEdge(CLK_PERIOD * 30);
            rst = 1'b0;
            WaitOffEdge((n <= 40) ? n : CLK_PERIOD * (n - 40));
        end
        `uvm_info("DIRECTED", "DIRECTED rcc_reset_widths", UVM_LOW)
    endtask

    int Len;

    // Drives the reset pulses, waits for the run length, then ends the simulation.
    initial
    begin
        rst = 1'b0;
        #(3 * CLK_PERIOD + 1);
        for (int p = 0; p < NPULSE; p++)
        begin
            rst = 1'b1;
            WaitOffEdge(CLK_PERIOD * (50 + $urandom_range(0, 100)) + $urandom_range(0, CLK_PERIOD - 1));
            if ($urandom_range(0, 1) == 0)
            begin
                Len = $urandom_range(1, 40);
            end
            else
            begin
                Len = CLK_PERIOD * $urandom_range(1, 30) + $urandom_range(0, CLK_PERIOD - 1);
            end
            rst = 1'b0;
            WaitOffEdge(Len);
        end
        ResetLowPhase();
        ResetInterrupted();
        ResetHighPhase();
        ResetWidths();
        rst = 1'b1;
        WaitOffEdge(CLK_PERIOD * 100);
        while ($time < CLK_PERIOD * MIN_CYCLES)
        begin
            #(CLK_PERIOD);
        end
        Done = 1'b1;
        #1;
        uvm_pkg::uvm_report_server::get_server().report_summarize();
        $finish;
    end

endmodule

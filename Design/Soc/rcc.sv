// Instantiated in riscv_soc as Rcc and in rcc_top as Dut.
module rcc
#(
    parameter int PCLK_DIV = 1
)
(
    input  logic clk,
    input  logic rst,

    output logic PClk,
    output logic ARst,
    output logic PRst
);

    localparam int HIGH_CYCLES = PCLK_DIV / 2;
    localparam int CNT_W       = (PCLK_DIV > 1) ? $clog2(PCLK_DIV) : 1;

    if (PCLK_DIV < 1)
    begin : g_bad_div
        $error("rcc: PCLK_DIV must be >= 1");
    end

    logic AMeta;
    logic PMeta;

    // Releases the ACLK-domain reset ARst through a two-flop synchroniser after the asynchronous reset deasserts.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            AMeta <= 1'b0;
            ARst  <= 1'b0;
        end
        else
        begin
            AMeta <= 1'b1;
            ARst  <= AMeta;
        end
    end

    // Releases the PClk-domain reset PRst through a two-flop synchroniser after the asynchronous reset deasserts.
    always_ff @(posedge PClk or negedge rst)
    begin
        if (!rst)
        begin
            PMeta <= 1'b0;
            PRst  <= 1'b0;
        end
        else
        begin
            PMeta <= 1'b1;
            PRst  <= PMeta;
        end
    end

    if (PCLK_DIV == 1)
    begin : g_follow
        // Drives PClk directly from clk when the divider is one.
        always_comb
        begin
            PClk = clk;
        end
    end
    else
    begin : g_divide
        logic [CNT_W-1:0] Count;

        // Divides clk by PCLK_DIV into PClk with the configured high cycle count.
        always_ff @(posedge clk or negedge ARst)
        begin
            if (!ARst)
            begin
                Count <= '0;
                PClk  <= 1'b0;
            end
            else
            begin
                if (Count < CNT_W'(HIGH_CYCLES))
                begin
                    PClk <= 1'b1;
                end
                else
                begin
                    PClk <= 1'b0;
                end
                if (Count == CNT_W'(PCLK_DIV - 1))
                begin
                    Count <= '0;
                end
                else
                begin
                    Count <= Count + 1'b1;
                end
            end
        end
    end

endmodule

import uvm_pkg::*;

// Used by rcc_top via bind rcc as RccSva.
module rcc_sva #(parameter int PCLK_DIV = 1)
(
    input logic clk,
    input logic rst,
    input logic PClk,
    input logic ARst,
    input logic PRst,
    input logic Done
);
    localparam int HIGH_CYCLES = PCLK_DIV / 2;
    localparam int LOW_CYCLES  = PCLK_DIV - HIGH_CYCLES;
    localparam int NCOV        = 14;

    localparam int C_RST_LOW   = 0;
    localparam int C_ARST_REL  = 1;
    localparam int C_PRST_REL  = 2;
    localparam int C_FALL_HIGH = 3;
    localparam int C_FALL_LOW  = 4;
    localparam int C_FALL_PHI  = 5;
    localparam int C_PERIOD    = 6;
    localparam int C_SHAPE     = 7;
    localparam int C_FOLLOW    = 8;
    localparam int C_HOLD_LOW  = 9;
    localparam int C_PHASE     = 10;
    localparam int C_PCLK_EDGE = 11;
    localparam int C_FALL_PLO  = 12;
    localparam int C_FALL_EARLY = 13;

    int    Hits    [NCOV];
    string Names   [NCOV];
    bit    Applies [NCOV];

    // Increments the hit count of a cover.
    function automatic void Hit(int Idx);
        Hits[Idx]++;
    endfunction

    // Sets the cover names, clears the hit counts and enables the covers that apply to this PCLK_DIV.
    initial
    begin
        Names[C_RST_LOW]   = "rst low gives ARst and PRst low";
        Names[C_ARST_REL]  = "ARst release";
        Names[C_PRST_REL]  = "PRst release";
        Names[C_FALL_HIGH] = "rst falls while clk high";
        Names[C_FALL_LOW]  = "rst falls while clk low";
        Names[C_FALL_PHI]  = "rst falls while PClk high";
        Names[C_PERIOD]    = "full PClk period";
        Names[C_SHAPE]     = "PClk high width, low width, next rise";
        Names[C_FOLLOW]    = "PClk follows clk";
        Names[C_HOLD_LOW]  = "PClk low while ARst low";
        Names[C_PHASE]     = "PClk rises one clk edge after ARst";
        Names[C_PCLK_EDGE] = "PClk changes at a clk rising edge";
        Names[C_FALL_PLO]  = "rst falls while released and PClk low";
        Names[C_FALL_EARLY] = "rst falls before PRst release";
        foreach (Hits[i])
        begin
            Hits[i]    = 0;
            Applies[i] = 1'b1;
        end
        Applies[C_SHAPE]     = (PCLK_DIV > 1);
        Applies[C_FOLLOW]    = (PCLK_DIV == 1);
        Applies[C_HOLD_LOW]  = (PCLK_DIV > 1);
        Applies[C_PHASE]     = (PCLK_DIV > 1);
        Applies[C_PCLK_EDGE] = (PCLK_DIV > 1);
    end

    // At end of test, reports every applicable cover that never hit.
    always @(posedge Done)
    begin
        for (int k = 0; k < NCOV; k++)
        begin
            if (Applies[k] && Hits[k] == 0)
            begin
                uvm_report_error("RCC_COVER", $sformatf("PCLK_DIV=%0d cover never hit: %s", PCLK_DIV, Names[k]));
            end
        end
    end

    int ACnt = 0;
    int PCnt = 0;

    // Counts clk edges since rst rose, saturating at 2.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ACnt <= 0;
        end
        else if (ACnt < 2)
        begin
            ACnt <= ACnt + 1;
        end
    end

    // Counts PClk edges since rst rose, saturating at 2.
    always @(posedge PClk or negedge rst)
    begin
        if (!rst)
        begin
            PCnt <= 0;
        end
        else if (PCnt < 2)
        begin
            PCnt <= PCnt + 1;
        end
    end

    // Checks that rst low clears ARst and PRst at once, also between clock edges.
    always_comb
    begin
        // Checks that ARst and PRst are low whenever rst is low.
        assert final (rst !== 1'b0 || (ARst === 1'b0 && PRst === 1'b0))
            else uvm_report_error("SVA_RCC", "rst low but ARst or PRst not low");
        // Records a hit when rst is low and both resets are low.
        cover final (rst === 1'b0 && ARst === 1'b0 && PRst === 1'b0)
            Hit(C_RST_LOW);
    end

    // Checks that ARst releases exactly two clk edges after rst rises.
    a_arst_rel: assert property (@(posedge clk) ARst === (ACnt == 2))
        else uvm_report_error("SVA_RCC", "ARst release not two clk edges after rst rises");
    // Records each rising edge of ARst.
    a_arst_rel_cover: cover property (@(posedge clk) $rose(ARst))
        Hits[C_ARST_REL]++;

    realtime LastClk  = 0;
    realtime LastPClk = 0;
    // Records the time of each clk rising edge.
    always @(posedge clk)
    begin
        LastClk = $realtime;
    end
    // Records the time of each PClk rising edge.
    always @(posedge PClk)
    begin
        LastPClk = $realtime;
    end

    // Triggers the ARst edge check on each ARst rise.
    always @(posedge ARst)
    begin
        // Checks that ARst rises at the time of the last clk rising edge.
        a_arst_edge: assert ($realtime == LastClk)
            else uvm_report_error("SVA_RCC", "ARst rose away from a clk rising edge");
    end

    // Checks that PRst releases exactly two PClk edges after rst rises.
    a_prst_rel: assert property (@(posedge PClk) PRst === (PCnt == 2))
        else uvm_report_error("SVA_RCC", "PRst release not two PClk edges after rst rises");
    // Records each rising edge of PRst.
    a_prst_rel_cover: cover property (@(posedge PClk) $rose(PRst))
        Hits[C_PRST_REL]++;

    // Triggers the PRst edge check on each PRst rise.
    always @(posedge PRst)
    begin
        // Checks that PRst rises at the time of the last PClk rising edge.
        a_prst_edge: assert ($realtime == LastPClk)
            else uvm_report_error("SVA_RCC", "PRst rose away from a PClk rising edge");
    end

    // Records a rst fall while clk is high.
    c_fall_high: cover property (@(negedge rst) clk === 1'b1)
        Hits[C_FALL_HIGH]++;
    // Records a rst fall while clk is low.
    c_fall_low:  cover property (@(negedge rst) clk === 1'b0)
        Hits[C_FALL_LOW]++;
    // Records a rst fall while PClk is high.
    c_fall_phi:  cover property (@(negedge rst) PClk === 1'b1)
        Hits[C_FALL_PHI]++;
    // Records a rst fall during operation while PClk is low.
    c_fall_plo:  cover property (@(negedge rst) PRst === 1'b1 && PClk === 1'b0)
        Hits[C_FALL_PLO]++;

    // Checks at each rst fall that neither reset had released early.
    a_fall_rel: assert property (@(negedge rst) rst === 1'b1 |-> ARst === (ACnt == 2) && PRst === (PCnt == 2))
        else uvm_report_error("SVA_RCC", "ARst or PRst wrong when rst falls");
    // Records a rst fall before PRst has released.
    a_fall_rel_cover: cover property (@(negedge rst) rst === 1'b1 && PRst === 1'b0)
        Hits[C_FALL_EARLY]++;

    if (PCLK_DIV == 1)
    begin : g_follow
        // Checks and covers that PClk follows clk when PCLK_DIV is 1.
        always_comb
        begin
            // Checks that PClk equals clk.
            assert final (PClk === clk)
                else uvm_report_error("SVA_RCC", "PClk differs from clk at PCLK_DIV = 1");
            // Records a hit when PClk and clk are both high.
            cover final (PClk === 1'b1 && clk === 1'b1)
                Hit(C_FOLLOW);
        end
        // Records PClk edges where PRst is high on two consecutive edges.
        c_period: cover property (@(posedge PClk) PRst ##1 PRst)
            Hits[C_PERIOD]++;
    end
    else
    begin : g_divide
        // Checks the PClk period and shape after ARst release.
        a_period: assert property (@(posedge clk) disable iff ($sampled(ARst) !== 1'b1)
            $rose(PClk) |-> ##PCLK_DIV $rose(PClk))
            else uvm_report_error("SVA_RCC", "PClk period is not PCLK_DIV clk cycles");
        // Records a full PClk period, measured in clk cycles.
        c_period: cover property (@(posedge clk) disable iff ($sampled(ARst) !== 1'b1)
            $rose(PClk) ##PCLK_DIV $rose(PClk))
            Hits[C_PERIOD]++;

        // Checks the PClk high and low widths after each rising edge.
        a_high: assert property (@(posedge clk) disable iff ($sampled(ARst) !== 1'b1)
            $rose(PClk) |-> PClk [*HIGH_CYCLES] ##1 !PClk [*LOW_CYCLES] ##1 PClk)
            else uvm_report_error("SVA_RCC", "PClk high or low width wrong");
        // Records the PClk high and low widths after each rising edge.
        c_high: cover property (@(posedge clk) disable iff ($sampled(ARst) !== 1'b1)
            $rose(PClk) ##0 PClk [*HIGH_CYCLES] ##1 !PClk [*LOW_CYCLES] ##1 PClk)
            Hits[C_SHAPE]++;

        // Checks and covers that PClk is low while ARst is low.
        always_comb
        begin
            // Checks that PClk is low while ARst is low.
            assert final (ARst !== 1'b0 || PClk === 1'b0)
                else uvm_report_error("SVA_RCC", "PClk not low while ARst low");
            // Records a hit when ARst and PClk are both low.
            cover final (ARst === 1'b0 && PClk === 1'b0)
                Hit(C_HOLD_LOW);
        end

        // Checks that the first PClk rise follows the first clk edge after ARst rises.
        a_phase: assert property (@(posedge clk) disable iff (rst !== 1'b1) $rose(ARst) |=> $rose(PClk))
            else uvm_report_error("SVA_RCC", "PClk did not rise at the first clk edge after ARst");
        // Records each PClk rise that follows an ARst rise.
        c_phase: cover property (@(posedge clk) $rose(ARst) ##1 $rose(PClk))
            Hits[C_PHASE]++;

        // Checks each PClk change against the clk rising edge while ARst is high.
        always @(PClk)
        begin
            if (ARst === 1'b1)
            begin
                // Checks that PClk changes only at a clk rising edge.
                a_pclk_edge: assert ($realtime == LastClk)
                    else uvm_report_error("SVA_RCC", "PClk changed away from a clk rising edge");
                // Records each PClk change at a clk rising edge while ARst is high.
                c_pclk_edge: cover (1'b1)
                    Hits[C_PCLK_EDGE]++;
            end
        end
    end

endmodule

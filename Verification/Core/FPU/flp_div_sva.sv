import uvm_pkg::*;
import shared_pkg::*;

// Used by flp_divsqrt via bind as FlpDivSva.
module flp_div_sva #(parameter int FRAC_BITS = 23) (
    input logic clk, rst,
    input flp_div_state_t state_reg,
    input logic [FRAC_BITS:0] DividerMantRes
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that the quotient significand lies in (0.5, 2) during ROUND_DIV.
    a_quotient_range: assert property ((state_reg == ROUND_DIV) |-> (DividerMantRes[FRAC_BITS] || DividerMantRes[FRAC_BITS-1]))
        else uvm_report_error("SVA_FLP_DIV", "quotient significand outside (0.5, 2) in ROUND_DIV");
    // Covers the divider in ROUND_DIV.
    a_quotient_range_cover: cover property (state_reg == ROUND_DIV);
    // Covers a ROUND_DIV quotient whose leading bit is clear.
    c_quotient_low: cover property ((state_reg == ROUND_DIV) && !DividerMantRes[FRAC_BITS]);

endmodule

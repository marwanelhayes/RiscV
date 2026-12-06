// =============================================================================
// booth_multiplier_seq.sv
// -----------------------------------------------------------------------------
// Iterative radix-2 Booth multiplier for the FPU significand product.
//
// Responsibilities:
//   - Multiply two unsigned (FRAC_BITS+1)-bit significands into an exact
//     2*(FRAC_BITS+1)-bit product
//   - Spread the FRAC_BITS+2 Booth iterations over STAGES cycles
//     (ITERS_PER_CYCLE = ceil((FRAC_BITS+2) / STAGES) iterations per cycle)
//   - Provide busy/done handshake: start is taken while idle, done is high for
//     one cycle and product holds until the next start
//
// Parameters:
//   - FRAC_BITS: Fraction bits (23 for single, 52 for double)
//   - STAGES: Number of cycles the iterations are spread over (default 4)
// =============================================================================
module booth_multiplier_seq
#(
    parameter int FRAC_BITS = 23,
    parameter int STAGES    = 4
)(
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic [FRAC_BITS:0] mant_a,
    input  logic [FRAC_BITS:0] mant_b,
    output logic busy,
    output logic done,
    output logic signed [((2*FRAC_BITS)+1):0] product
);


    localparam int TOTAL_ITERS = FRAC_BITS + 2;
    localparam int ITER_BITS = (TOTAL_ITERS > 1) ? $clog2(TOTAL_ITERS + 1) : 1;
    localparam int ITERS_PER_CYCLE = (TOTAL_ITERS + STAGES - 1) / STAGES;

    logic busy_reg, busy_next;
    logic done_reg, done_next;
    logic [FRAC_BITS:0] mant_a_reg, mant_a_next;
    logic [FRAC_BITS:0] mant_b_reg, mant_b_next;
    logic signed [((2*FRAC_BITS)+1):0] acc_reg, acc_next;
    logic [ITER_BITS-1:0] iter_reg, iter_next;
    logic signed [((2*FRAC_BITS)+1):0] product_reg, product_next;

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            busy_reg <= 1'b0;
            done_reg <= 1'b0;
            mant_a_reg <= '0;
            mant_b_reg <= '0;
            acc_reg <= '0;
            iter_reg <= '0;
            product_reg <= '0;
        end
        else
        begin
            busy_reg <= busy_next;
            done_reg <= done_next;
            mant_a_reg <= mant_a_next;
            mant_b_reg <= mant_b_next;
            acc_reg <= acc_next;
            iter_reg <= iter_next;
            product_reg <= product_next;
        end
    end

    always_comb
    begin: comb
        logic signed [((2*FRAC_BITS)+1):0] acc_work;
        logic signed [((2*FRAC_BITS)+1):0] multiplicand_used;
        logic [FRAC_BITS+2:0] multiplier_used;
        logic [ITER_BITS-1:0] iter_work;

        busy_next = busy_reg;
        done_next = 1'b0;
        mant_a_next = mant_a_reg;
        mant_b_next = mant_b_reg;
        acc_next = acc_reg;
        iter_next = iter_reg;
        product_next = product_reg;

        acc_work = acc_reg;
        multiplicand_used = {{(FRAC_BITS+1){1'b0}}, mant_a_reg};
        multiplier_used = {1'b0, mant_b_reg, 1'b0};
        iter_work = iter_reg;

        if (start && !busy_reg)
        begin
            mant_a_next = mant_a;
            mant_b_next = mant_b;
            acc_next = '0;
            iter_next = '0;
            product_next = '0;
            busy_next = 1'b1;
        end
        else if (busy_reg)
        begin
            for (int i = 0; i < ITERS_PER_CYCLE; i++)
            begin
                if (int'(iter_work) < TOTAL_ITERS)
                begin
                    case ({multiplier_used[iter_work+1], multiplier_used[iter_work]})
                        2'b01: acc_work = acc_work + (multiplicand_used <<< iter_work);
                        2'b10: acc_work = acc_work - (multiplicand_used <<< iter_work);
                        default: acc_work = acc_work;
                    endcase
                    iter_work = iter_work + 1'b1;
                end
            end

            acc_next = acc_work;
            iter_next = iter_work;

            if (int'(iter_work) >= TOTAL_ITERS)
            begin
                product_next = acc_work;
                busy_next = 1'b0;
                done_next = 1'b1;
            end
        end
    end: comb

    always_comb
    begin
        busy = busy_reg;
        done = done_reg;
        product = product_reg;
    end

endmodule: booth_multiplier_seq

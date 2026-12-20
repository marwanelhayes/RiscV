import shared_pkg::*;

// Used by no unit in the current file lists; flp_divsqrt implements division and square root.
module flp_sqrt
#(
    parameter flp_t PRECISION   = SINGLE,
    localparam int  WIDTH       = (PRECISION == SINGLE) ? 32 : 64
)(
    input   logic clk,
    input   logic rst,

    input   logic valid,
    input   logic [WIDTH-1:0] a,
    input   round_mode_t round_mode,

    output  logic busy,
    output  logic done,
    output  fflags_t Fflags,

    output  logic [WIDTH-1:0] result
);


    localparam int  EXP_BITS    = (PRECISION == SINGLE) ? 8  : 11;
    localparam int  FRAC_BITS   = (PRECISION == SINGLE) ? 23 : 52;
    localparam int  BIAS        = (PRECISION == SINGLE) ? 127: 1023;
    localparam int SIG_W  = FRAC_BITS + 1;
    localparam int ROOT_W = SIG_W + 2;
    localparam int RAD_W  = 2 * ROOT_W;
    localparam logic [WIDTH-1:0] CANONICAL_NAN = {1'b0, {EXP_BITS{1'b1}}, 1'b1, {(FRAC_BITS-1){1'b0}}};

    flp_sqrt_state_t state_reg, state_next;
    round_mode_t round_mode_reg, round_mode_next;
    logic [WIDTH-1:0] a_reg, a_next;
    logic [RAD_W-1:0] rad_reg, rad_next;
    logic [ROOT_W-1:0] root_reg, root_next;
    logic [ROOT_W+1:0] rem_reg, rem_next;
    logic [$clog2(ROOT_W+1)-1:0] count_reg, count_next;
    int unsigned scale_reg, scale_next;
    logic signed [EXP_BITS+1:0] exp_reg, exp_next;
    fflags_t Fflags_reg, Fflags_next;
    logic [WIDTH-1:0] result_reg, result_next;

    logic [3:0] class_in;
    logic [SIG_W-1:0] sig;
    logic signed [EXP_BITS+1:0] exp_unb;
    int unsigned scale;
    logic [ROOT_W+1:0] trial;
    logic signed [EXP_BITS+2:0] res_exp;
    logic [SIG_W:0] res_sig;
    logic g, s, up;

    // Classifies an operand as zero, infinity, NaN or subnormal from its exponent and fraction.
    function automatic logic [3:0] classify_value(
        input logic [EXP_BITS-1:0] exp,
        input logic [FRAC_BITS-1:0] frac
    );
        logic [3:0] classification;
        classification[0] = (exp == '0) && (frac == '0);
        classification[1] = (exp == {EXP_BITS{1'b1}}) && (frac == '0);
        classification[2] = (exp == {EXP_BITS{1'b1}}) && (frac != '0);
        classification[3] = (exp == '0) && (frac != '0);
        classify_value = classification;
    endfunction: classify_value

    // Registers the FSM state, operand, rounding mode, root iteration state, flags and result.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            state_reg <= SQRT_INIT;
            round_mode_reg <= RNE;
            a_reg <= '0;
            rad_reg <= '0;
            root_reg <= '0;
            rem_reg <= '0;
            count_reg <= '0;
            scale_reg <= '0;
            exp_reg <= '0;
            Fflags_reg <= '0;
            result_reg <= '0;
        end
        else
        begin
            state_reg <= state_next;
            round_mode_reg <= round_mode_next;
            a_reg <= a_next;
            rad_reg <= rad_next;
            root_reg <= root_next;
            rem_reg <= rem_next;
            count_reg <= count_next;
            scale_reg <= scale_next;
            exp_reg <= exp_next;
            Fflags_reg <= Fflags_next;
            result_reg <= result_next;
        end
    end

    logic SignIn;
    logic [EXP_BITS-1:0] ExpIn, ExpA;
    logic [FRAC_BITS-1:0] FracIn, FracA;

    // Splits the input and the operand register into sign, exponent and fraction.
    always_comb
    begin
        SignIn = a[WIDTH-1];
        ExpIn  = a[WIDTH-2 -: EXP_BITS];
        FracIn = a[FRAC_BITS-1:0];
        ExpA   = a_reg[WIDTH-2 -: EXP_BITS];
        FracA  = a_reg[FRAC_BITS-1:0];
    end

    // Computes the next FSM state: special-case results, normalisation, root iteration, rounding and result output.
    always_comb
    begin: comb
        state_next = state_reg;
        round_mode_next = round_mode_reg;
        a_next = a_reg;
        rad_next = rad_reg;
        root_next = root_reg;
        rem_next = rem_reg;
        count_next = count_reg;
        scale_next = scale_reg;
        exp_next = exp_reg;
        Fflags_next = Fflags_reg;
        result_next = result_reg;

        class_in = classify_value(ExpIn, FracIn);
        sig = '0;
        exp_unb = '0;
        scale = 0;
        trial = '0;
        res_exp = '0;
        res_sig = '0;
        g = 1'b0;
        s = 1'b0;
        up = 1'b0;

        busy = (state_reg != SQRT_IDLE) && (state_reg != SQRT_INIT) && (state_reg != SQRT_DONE);
        done = (state_reg == SQRT_DONE);
        Fflags = Fflags_reg;
        result = result_reg;

        // Steps the square-root FSM through init, idle, normalise, iterate, round and done.
        case (state_reg)
            SQRT_INIT,
            SQRT_IDLE:
            begin
                state_next = SQRT_IDLE;
                Fflags_next = '0;
                result_next = '0;
                if (valid)
                begin
                    a_next = a;
                    round_mode_next = round_mode;
                    state_next = SQRT_DONE;
                    if (class_in[2])
                    begin
                        result_next = CANONICAL_NAN;
                        Fflags_next.NV = !FracIn[FRAC_BITS-1];
                    end
                    else if (class_in[0])
                    begin
                        result_next = a;
                    end
                    else if (SignIn)
                    begin
                        result_next = CANONICAL_NAN;
                        Fflags_next.NV = 1'b1;
                    end
                    else if (class_in[1])
                    begin
                        result_next = a;
                    end
                    else
                    begin
                        state_next = SQRT_NORM;
                    end
                end
            end

            SQRT_NORM:
            begin
                if (ExpA == '0)
                begin
                    sig = {1'b0, FracA};
                    exp_unb = 1 - BIAS;
                    for (int i = 0; i < SIG_W; i++)
                    begin
                        if (!sig[SIG_W-1])
                        begin
                            sig = sig << 1;
                            exp_unb = exp_unb - 1;
                        end
                    end
                end
                else
                begin
                    sig = {1'b1, FracA};
                    exp_unb = $signed({2'b00, ExpA}) - BIAS;
                end
                scale = RAD_W - SIG_W - 1;
                if (((exp_unb - FRAC_BITS - scale) % 2) != 0)
                    scale = scale + 1;
                rad_next = RAD_W'(sig) << scale;
                scale_next = scale;
                exp_next = exp_unb;
                root_next = '0;
                rem_next = '0;
                count_next = '0;
                state_next = SQRT_ITER;
            end

            SQRT_ITER:
            begin
                rem_next = {rem_reg[ROOT_W-1:0], rad_reg[RAD_W-1 -: 2]};
                rad_next = rad_reg << 2;
                trial = {root_reg, 2'b01};
                if (rem_next >= trial)
                begin
                    rem_next = rem_next - trial;
                    root_next = {root_reg[ROOT_W-2:0], 1'b1};
                end
                else
                begin
                    root_next = {root_reg[ROOT_W-2:0], 1'b0};
                end
                count_next = count_reg + 1'b1;
                if (count_reg == ROOT_W - 1)
                    state_next = SQRT_ROUND;
            end

            SQRT_ROUND:
            begin
                res_exp = (exp_reg - FRAC_BITS - $signed(scale_reg)) / 2;
                if (root_reg[ROOT_W-1])
                begin
                    res_sig = {1'b0, root_reg[ROOT_W-1 -: SIG_W]};
                    g = root_reg[ROOT_W-SIG_W-1];
                    s = (root_reg[ROOT_W-SIG_W-2:0] != 0) || (rem_reg != 0);
                    res_exp = res_exp + (ROOT_W - 1);
                end
                else
                begin
                    res_sig = {1'b0, root_reg[ROOT_W-2 -: SIG_W]};
                    g = root_reg[ROOT_W-SIG_W-2];
                    s = (rem_reg != 0);
                    res_exp = res_exp + (ROOT_W - 2);
                end
                // Rounds the root significand up for the rounding mode from the guard and sticky bits.
                case (round_mode_reg)
                    RTZ, RDN: up = 1'b0;
                    RUP:      up = g | s;
                    RMM:      up = g;
                    default:  up = g & (s | res_sig[0]);
                endcase
                res_sig = res_sig + up;
                if (res_sig[SIG_W])
                begin
                    res_sig = res_sig >> 1;
                    res_exp = res_exp + 1;
                end
                result_next = {1'b0, EXP_BITS'(res_exp + BIAS), res_sig[FRAC_BITS-1:0]};
                Fflags_next = '0;
                Fflags_next.NX = g | s;
                state_next = SQRT_DONE;
            end

            SQRT_DONE:
            begin
                state_next = SQRT_IDLE;
            end

            default:
            begin
                state_next = SQRT_IDLE;
            end
        endcase
    end: comb

endmodule: flp_sqrt

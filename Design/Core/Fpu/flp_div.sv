import shared_pkg::*;

// Used by no unit in the current file lists; flp_divsqrt implements division and square root.
module flp_div
#(
    parameter flp_t PRECISION   = SINGLE,
    parameter int   STAGES      = 4,
    localparam int  WIDTH       = (PRECISION == SINGLE) ? 32 : 64
)(
    input  logic [WIDTH-1:0] a,
    input  logic [WIDTH-1:0] b,

    input  logic clk,
    input  logic rst,

    input  logic valid,
    input  round_mode_t round_mode,

    output logic [WIDTH-1:0] result,
    output logic busy,
    output logic done,
    output fflags_t Fflags
);

    localparam int  EXP_BITS    = (PRECISION == SINGLE) ? 8  : 11;
    localparam int  FRAC_BITS   = (PRECISION == SINGLE) ? 23 : 52;
    localparam int  BIAS        = (PRECISION == SINGLE) ? 127: 1023;
    localparam int  EXTRA       = (PRECISION == SINGLE) ? 3 : 6;
    localparam logic [WIDTH-1:0] CanonicalNan = {1'b0, {EXP_BITS{1'b1}}, 1'b1, {(FRAC_BITS-1){1'b0}}};

    logic [WIDTH-1:0] a_reg, a_next;
    logic [WIDTH-1:0] b_reg, b_next;
    round_mode_t round_mode_reg, round_mode_next;
    flp_div_state_t state_reg, state_next;

    logic SignRes_reg, SignRes_next;
    logic signed [EXP_BITS+1:0] ExpDiff_reg, ExpDiff_next;
    logic [FRAC_BITS:0] MantA_reg, MantA_next;
    logic [FRAC_BITS:0] MantB_reg, MantB_next;
    logic DividerStart_reg, DividerStart_next;

    fflags_t Fflags_reg, Fflags_next;
    logic [WIDTH-1:0] result_reg, result_next;

    logic [$clog2(FRAC_BITS+1)-1:0] LeadZeroCountA, LeadZeroCountB;
    logic MantAIsZero, MantBIsZero;

    logic DividerDone;
    logic [FRAC_BITS:0] DividerMantRes;
    logic DividerGuard, DividerRound, DividerSticky;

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

    // Rounds a finite non-zero magnitude with the given mode and packs it as an IEEE 754 value with the inexact, underflow and overflow flags.
    function automatic logic [WIDTH+2:0] RoundPack
    (
        input logic sign,
        input logic signed [EXP_BITS+1:0] exponent_in,
        input logic [FRAC_BITS:0] mantissa,
        input logic g,
        input logic r,
        input logic s,
        input round_mode_t mode_in
    );
        logic [FRAC_BITS+3:0] m;
        logic signed [EXP_BITS+1:0] e;
        logic [FRAC_BITS+1:0] q;
        logic round_bit;
        logic sticky;
        logic round_up;
        logic to_inf;
        logic signed [EXP_BITS+2:0] shift;
        logic [FRAC_BITS:0] win;
        logic win_round;
        logic win_sticky;
        logic win_up;
        logic tiny;
        logic nx;
        logic of;
        logic [WIDTH-1:0] res;

        m = {mantissa, g, r, s};
        e = exponent_in;

        if (!m[FRAC_BITS+3] && (e > 1))
        begin
            m = {m[FRAC_BITS+3:1] << 1, m[0]};
            e = e - 1;
        end

        tiny = (e < 1) || !m[FRAC_BITS+3];
        win = '0;
        win_round = 1'b0;
        win_sticky = 1'b0;
        if (e == 0)
        begin
            win = m[FRAC_BITS+3:3];
            win_round = m[2];
            win_sticky = m[1] | m[0];
        end
        else if ((e == 1) && !m[FRAC_BITS+3])
        begin
            win = m[FRAC_BITS+2:2];
            win_round = m[1];
            win_sticky = m[0];
        end
        // Decides whether the subnormal window rounds up, to detect a result that rounds to the smallest normal number.
        case (mode_in)
            RTZ: win_up = 1'b0;
            RDN: win_up = (win_round | win_sticky) && sign;
            RUP: win_up = (win_round | win_sticky) && !sign;
            RMM: win_up = win_round;
            default: win_up = win_round && (win_sticky || win[0]);
        endcase
        if ((&win) && win_up)
        begin
            tiny = 1'b0;
        end

        if (e < 1)
        begin
            shift = 1 - e;
            if (shift > FRAC_BITS + 3)
            begin
                shift = FRAC_BITS + 3;
            end
            m = {m[FRAC_BITS+3:1] >> shift,
                 m[0] | (|(m[FRAC_BITS+3:1] & ~({(FRAC_BITS+3){1'b1}} << shift)))};
            e = 1;
        end

        round_bit = m[2];
        sticky = m[1] | m[0];
        nx = round_bit | sticky;
        // Decides whether the result magnitude rounds up for the rounding mode.
        case (mode_in)
            RTZ: round_up = 1'b0;
            RDN: round_up = (round_bit | sticky) && sign;
            RUP: round_up = (round_bit | sticky) && !sign;
            RMM: round_up = round_bit;
            default: round_up = round_bit && (sticky || m[3]);
        endcase

        q = {1'b0, m[FRAC_BITS+3:3]} + round_up;
        if (q[FRAC_BITS+1])
        begin
            q = q >> 1;
            e = e + 1'b1;
        end

        if (mode_in == RTZ)
        begin
            to_inf = 1'b0;
        end
        else if (mode_in == RDN)
        begin
            to_inf = sign;
        end
        else if (mode_in == RUP)
        begin
            to_inf = !sign;
        end
        else
        begin
            to_inf = 1'b1;
        end

        of = 1'b0;
        if (!q[FRAC_BITS])
        begin
            res = {sign, {EXP_BITS{1'b0}}, q[FRAC_BITS-1:0]};
        end
        else if (e >= (2**EXP_BITS - 1))
        begin
            of = 1'b1;
            nx = 1'b1;
            if (to_inf)
            begin
                res = {sign, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
            end
            else
            begin
                res = {sign, {(EXP_BITS-1){1'b1}}, 1'b0, {FRAC_BITS{1'b1}}};
            end
        end
        else
        begin
            res = {sign, e[EXP_BITS-1:0], q[FRAC_BITS-1:0]};
        end

        RoundPack = {nx, tiny && nx, of, res};
    endfunction: RoundPack

    // Registers the operands, rounding mode, FSM state, intermediate fields, flags and result.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            a_reg <= '0;
            b_reg <= '0;
            round_mode_reg <= RNE;
            state_reg <= INIT_DIV;
            SignRes_reg <= 1'b0;
            ExpDiff_reg <= '0;
            MantA_reg <= '0;
            MantB_reg <= '0;
            DividerStart_reg <= 1'b0;
            Fflags_reg <= '0;
            result_reg <= '0;
        end
        else
        begin
            a_reg <= a_next;
            b_reg <= b_next;
            round_mode_reg <= round_mode_next;
            state_reg <= state_next;
            SignRes_reg <= SignRes_next;
            ExpDiff_reg <= ExpDiff_next;
            MantA_reg <= MantA_next;
            MantB_reg <= MantB_next;
            DividerStart_reg <= DividerStart_next;
            Fflags_reg <= Fflags_next;
            result_reg <= result_next;
        end
    end

    logic SignA, SignB;
    logic [EXP_BITS-1:0] ExpA, ExpB;
    logic [FRAC_BITS-1:0] FracA, FracB;

    // Splits the operand registers into sign, exponent and fraction.
    always_comb
    begin
        SignA = a_reg[WIDTH-1];
        ExpA  = a_reg[WIDTH-2 -: EXP_BITS];
        FracA = a_reg[FRAC_BITS-1:0];
        SignB = b_reg[WIDTH-1];
        ExpB  = b_reg[WIDTH-2 -: EXP_BITS];
        FracB = b_reg[FRAC_BITS-1:0];
    end

    // Computes the next FSM state: special-case handling, operand normalisation, divider start, rounding and result output.
    always_comb
    begin: comb
        logic [3:0] class_a;
        logic [3:0] class_b;
        logic [WIDTH+2:0] packed_result;
        logic signed [EXP_BITS+1:0] ExpANorm;
        logic signed [EXP_BITS+1:0] ExpBNorm;

        a_next = a_reg;
        b_next = b_reg;
        round_mode_next = round_mode_reg;
        state_next = state_reg;
        SignRes_next = SignRes_reg;
        ExpANorm = '0;
        ExpBNorm = '0;
        ExpDiff_next = ExpDiff_reg;
        MantA_next = MantA_reg;
        MantB_next = MantB_reg;
        DividerStart_next = 1'b0;
        Fflags_next = Fflags_reg;
        result_next = result_reg;

        class_a = '0;
        class_b = '0;
        packed_result = '0;

        busy = (state_reg != IDLE_DIV) && (state_reg != DONE_DIV);
        done = (state_reg == DONE_DIV);
        result = result_reg;
        Fflags = Fflags_reg;

        // Steps the divide FSM through init, idle, operand split, divide, round and done.
        case (state_reg)
            INIT_DIV:
            begin
                state_next = IDLE_DIV;
                Fflags_next = '0;
                result_next = '0;
                busy = 1'b0;
                done = 1'b0;
            end

            IDLE_DIV:
            begin
                Fflags_next = '0;
                result_next = '0;
                if (valid)
                begin
                    a_next = a;
                    b_next = b;
                    round_mode_next = round_mode;
                    state_next = SPLIT_DIV;
                end
            end

            SPLIT_DIV:
            begin
                SignRes_next = SignA ^ SignB;
                ExpANorm = $signed({2'b00, ExpA});
                ExpBNorm = $signed({2'b00, ExpB});
                class_a = classify_value(ExpA, FracA);
                class_b = classify_value(ExpB, FracB);

                if (class_a[2] || class_b[2])
                begin
                    result_next = CanonicalNan;
                    Fflags_next.NV = (class_a[2] && !FracA[FRAC_BITS-1]) || (class_b[2] && !FracB[FRAC_BITS-1]);
                    state_next = DONE_DIV;
                end
                else if ((class_a[0] && class_b[0]) || (class_a[1] && class_b[1]))
                begin
                    result_next = CanonicalNan;
                    Fflags_next.NV = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (!class_a[2] && !class_a[1] && !class_a[0] && class_b[0])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
                    Fflags_next.DZ = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (class_a[0] && !class_b[0])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}};
                    state_next = DONE_DIV;
                end
                else if (class_a[1] && !class_b[1])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
                    state_next = DONE_DIV;
                end
                else if (!class_a[1] && class_b[1])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}};
                    state_next = DONE_DIV;
                end
                else
                begin
                    if (class_a[3])
                    begin
                        MantA_next = {FracA, 1'b0} << LeadZeroCountA;
                        ExpANorm = -$signed({1'b0, LeadZeroCountA});
                    end
                    else
                    begin
                        MantA_next = {1'b1, FracA};
                    end

                    if (class_b[3])
                    begin
                        MantB_next = {FracB, 1'b0} << LeadZeroCountB;
                        ExpBNorm = -$signed({1'b0, LeadZeroCountB});
                    end
                    else
                    begin
                        MantB_next = {1'b1, FracB};
                    end

                    if ({2'b00, ExpA} == '0 && !class_a[3])
                    begin
                        ExpANorm = 1;
                    end
                    if ({2'b00, ExpB} == '0 && !class_b[3])
                    begin
                        ExpBNorm = 1;
                    end

                    ExpDiff_next = ExpANorm - ExpBNorm + (EXP_BITS+2)'(BIAS);
                    DividerStart_next = 1'b1;
                    state_next = DIV_DIV;
                end
            end

            DIV_DIV:
            begin
                if (DividerDone)
                begin
                    state_next = ROUND_DIV;
                end
            end

            ROUND_DIV:
            begin
                packed_result = RoundPack(SignRes_reg, ExpDiff_reg, DividerMantRes,
                                          DividerGuard, DividerRound, DividerSticky, round_mode_reg);
                result_next = packed_result[WIDTH-1:0];
                Fflags_next = '0;
                Fflags_next.NX = packed_result[WIDTH+2];
                Fflags_next.UF = packed_result[WIDTH+1];
                Fflags_next.OF = packed_result[WIDTH];
                state_next = DONE_DIV;
            end

            DONE_DIV:
            begin
                state_next = IDLE_DIV;
            end

            default:
            begin
                state_next = IDLE_DIV;
            end
        endcase
    end: comb

    lzc_wr #(.WIDTH(FRAC_BITS + 1)) InputALZC(
        .A_in({FracA, 1'b0}),
        .leading_zeros(LeadZeroCountA),
        .is_zero(MantAIsZero)
    );

    lzc_wr #(.WIDTH(FRAC_BITS + 1)) InputBLZC(
        .A_in({FracB, 1'b0}),
        .leading_zeros(LeadZeroCountB),
        .is_zero(MantBIsZero)
    );

    non_restoring_divider_seq #(
        .FRAC_BITS(FRAC_BITS),
        .EXTRA(EXTRA),
        .STAGES(STAGES)
    ) divider_inst (
        .clk(clk),
        .rst(rst),
        .start(DividerStart_reg),
        .dividend(MantA_reg),
        .divisor(MantB_reg),
        .done(DividerDone),
        .quotient(DividerMantRes),
        .guard(DividerGuard),
        .round(DividerRound),
        .sticky(DividerSticky)
    );

endmodule: flp_div

// Instantiated in flp_div as divider_inst.
module non_restoring_divider_seq
#(
    parameter int FRAC_BITS = 23,
    parameter int EXTRA     = 3,
    parameter int STAGES    = 4
)(
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic [FRAC_BITS:0] dividend,
    input  logic [FRAC_BITS:0] divisor,
    output logic done,
    output logic [FRAC_BITS:0] quotient,
    output logic guard,
    output logic round,
    output logic sticky
);


    localparam int TOTAL_ITERS = FRAC_BITS + EXTRA + 1;
    localparam int ITER_BITS = (TOTAL_ITERS > 1) ? $clog2(TOTAL_ITERS + 1) : 1;
    localparam int ITERS_PER_CYCLE = (TOTAL_ITERS + STAGES - 1) / STAGES;

    logic busy_reg, busy_next;
    logic done_reg, done_next;
    logic signed [FRAC_BITS+2:0] a_reg, a_next;
    logic signed [FRAC_BITS+2:0] m_reg, m_next;
    logic [FRAC_BITS+EXTRA:0] q_reg, q_next;
    logic [ITER_BITS-1:0] iter_reg, iter_next;
    logic [FRAC_BITS:0] quotient_reg, quotient_next;
    logic guard_reg, guard_next;
    logic round_reg, round_next;
    logic sticky_reg, sticky_next;

    // Registers the divider busy and done flags, remainder, quotient, iteration count and the guard, round and sticky bits.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            busy_reg <= 1'b0;
            done_reg <= 1'b0;
            a_reg <= '0;
            m_reg <= '0;
            q_reg <= '0;
            iter_reg <= '0;
            quotient_reg <= '0;
            guard_reg <= 1'b0;
            round_reg <= 1'b0;
            sticky_reg <= 1'b0;
        end
        else
        begin
            busy_reg <= busy_next;
            done_reg <= done_next;
            a_reg <= a_next;
            m_reg <= m_next;
            q_reg <= q_next;
            iter_reg <= iter_next;
            quotient_reg <= quotient_next;
            guard_reg <= guard_next;
            round_reg <= round_next;
            sticky_reg <= sticky_next;
        end
    end

    // Loads the operands on start and performs non-restoring division steps until the quotient is complete.
    always_comb
    begin: comb
        logic signed [FRAC_BITS+2:0] a_work;
        logic signed [FRAC_BITS+2:0] a_next_work;
        logic [FRAC_BITS+EXTRA:0] q_work;
        logic [ITER_BITS-1:0] iter_work;

        busy_next = busy_reg;
        done_next = 1'b0;
        a_next = a_reg;
        m_next = m_reg;
        q_next = q_reg;
        iter_next = iter_reg;
        quotient_next = quotient_reg;
        guard_next = guard_reg;
        round_next = round_reg;
        sticky_next = sticky_reg;

        a_work = a_reg;
        a_next_work = '0;
        q_work = q_reg;
        iter_work = iter_reg;

        if (start && !busy_reg)
        begin
            a_next = {2'b00, dividend};
            m_next = {2'b00, divisor};
            q_next = '0;
            iter_next = '0;
            quotient_next = '0;
            guard_next = 1'b0;
            round_next = 1'b0;
            sticky_next = 1'b0;
            busy_next = 1'b1;
        end
        else if (busy_reg)
        begin
            a_work = a_reg;
            q_work = q_reg;
            iter_work = iter_reg;

            for (int i = 0; i < ITERS_PER_CYCLE; i++)
            begin
                if (iter_work < TOTAL_ITERS)
                begin
                    if (a_work[FRAC_BITS+2])
                    begin
                        a_next_work = a_work + m_reg;
                    end
                    else
                    begin
                        a_next_work = a_work - m_reg;
                    end

                    q_work = {q_work[FRAC_BITS + EXTRA - 1:0], ~a_next_work[FRAC_BITS+2]};
                    a_work = a_next_work <<< 1;
                    iter_work = iter_work + 1'b1;
                end
            end

            a_next = a_work;
            q_next = q_work;
            iter_next = iter_work;

            if (iter_work >= TOTAL_ITERS)
            begin
                a_next_work = a_work >>> 1;
                if (a_next_work[FRAC_BITS+2])
                begin
                    a_next_work = a_next_work + m_reg;
                end

                quotient_next = q_work[FRAC_BITS + EXTRA : EXTRA];
                guard_next = q_work[EXTRA-1];
                round_next = q_work[EXTRA-2];
                sticky_next = |q_work[EXTRA-3:0] | (|a_next_work);
                busy_next = 1'b0;
                done_next = 1'b1;
            end
        end
    end: comb

    // Drives the divider outputs from their registers.
    always_comb
    begin
        done = done_reg;
        quotient = quotient_reg;
        guard = guard_reg;
        round = round_reg;
        sticky = sticky_reg;
    end

endmodule: non_restoring_divider_seq

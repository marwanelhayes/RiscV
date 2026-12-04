// =============================================================================
// flp_div.sv
// -----------------------------------------------------------------------------
// Floating-point division unit for RISC-V FPU.
//
// Responsibilities:
//   - Perform IEEE 754 single/double precision division
//   - Handle special cases (NaN, infinity, zero, division by zero)
//   - Support all rounding modes (RNE, RTZ, RDN, RUP, RMM, DYN)
//   - Multi-cycle iterative division with configurable stages
//   - Provide busy/done handshake for flow control
//
// Parameters:
//   - PRECISION: SINGLE (32-bit) or DOUBLE (64-bit)
//   - WIDTH: Total bit width (32 or 64)
//   - EXP_BITS: Exponent bits (8 for single, 11 for double)
//   - FRAC_BITS: Fraction bits (23 for single, 52 for double)
//   - BIAS: Exponent bias (127 for single, 1023 for double)
//   - EXTRA: Extra bits for precision (3 for single, 6 for double)
//   - STAGES: Number of division iterations (default 4)
// =============================================================================
import shared_pkg::*;

module flp_div
#(
    parameter  flp_t PRECISION = SINGLE,
    parameter  int   STAGES    = 4,
    localparam int   WIDTH     = (PRECISION == SINGLE) ? 32 : 64 // FLEN; fixed by PRECISION, not overridable
)(
    // ─── Operand inputs ───────────────────────────────────────────────────────
    input  logic        [WIDTH-1:0] a,          // Dividend (numerator)
    input  logic        [WIDTH-1:0] b,          // Divisor (denominator)

    // ─── Clock and reset ───────────────────────────────────────────────────────
    input  logic                    clk,        // Clock signal
    input  logic                    rst,        // Asynchronous reset

    // ─── Control signals ───────────────────────────────────────────────────
    input  logic                    valid,      // Operation valid (start)
    input  round_mode_t             round_mode, // Rounding mode selection

    // ─── Result output ─────────────────────────────────────────────────────
    output logic        [WIDTH-1:0] result,     // Floating-point quotient
    output logic                    busy,
    output logic                    done,
    output logic                    Overflow,
    output logic                    Underflow,
    output logic                    NaN,
    output logic                    Inf,
    output logic                    Zero,
    output logic                    invalid
);

    localparam int EXP_BITS  = (PRECISION == SINGLE) ? 8  : 11;
    localparam int FRAC_BITS = (PRECISION == SINGLE) ? 23 : 52;
    localparam int BIAS      = (PRECISION == SINGLE) ? 127: 1023;
    localparam int EXTRA     = (PRECISION == SINGLE) ? 3 : 6;

    logic [WIDTH-1:0] a_reg, a_next;
    logic [WIDTH-1:0] b_reg, b_next;
    round_mode_t round_mode_reg, round_mode_next;
    flp_div_state_t state_reg, state_next;

    logic                       SignA_reg, SignA_next;
    logic                       SignB_reg, SignB_next;
    logic                       SignRes_reg, SignRes_next;
    logic                       AIsZero_reg, AIsZero_next;
    logic                       BIsZero_reg, BIsZero_next;
    logic                       AIsInf_reg, AIsInf_next;
    logic                       BIsInf_reg, BIsInf_next;
    logic                       AIsNan_reg, AIsNan_next;
    logic                       BIsNan_reg, BIsNan_next;
    logic                       AIsSub_reg, AIsSub_next;
    logic                       BIsSub_reg, BIsSub_next;
    logic signed [EXP_BITS+1:0] ExpA_reg, ExpA_next;
    logic signed [EXP_BITS+1:0] ExpB_reg, ExpB_next;
    logic signed [EXP_BITS+1:0] ExpDiff_reg, ExpDiff_next;
    logic        [FRAC_BITS:0]  MantA_reg, MantA_next;
    logic        [FRAC_BITS:0]  MantB_reg, MantB_next;
    logic                       DividerStart_reg, DividerStart_next;

    logic             Overflow_reg, Overflow_next;
    logic             Underflow_reg, Underflow_next;
    logic             NaN_reg, NaN_next;
    logic             Inf_reg, Inf_next;
    logic             Zero_reg, Zero_next;
    logic             Invalid_reg, Invalid_next;
    logic [WIDTH-1:0] result_reg, result_next;

    logic [$clog2(FRAC_BITS+1)-1:0] LeadZeroCountA, LeadZeroCountB;
    logic                           MantAIsZero, MantBIsZero;

    logic               DividerBusy, DividerDone;
    logic [FRAC_BITS:0] DividerMantRes;
    logic               DividerGuard, DividerRound, DividerSticky;

    function automatic logic [3:0] classify_value(
        input logic [EXP_BITS-1:0]  exp,
        input logic [FRAC_BITS-1:0] frac
    );
        logic [3:0] classification;
        classification[0] = (exp == '0) && (frac == '0);
        classification[1] = (exp == {EXP_BITS{1'b1}}) && (frac == '0);
        classification[2] = (exp == {EXP_BITS{1'b1}}) && (frac != '0);
        classification[3] = (exp == '0) && (frac != '0);
        classify_value = classification;
    endfunction: classify_value

    // Round a finite, non-zero magnitude and pack it as IEEE 754, including
    // subnormal results (gradual underflow). exponent_in is the biased
    // exponent of mantissa[FRAC_BITS]; g/r are the next two bits and s is
    // the sticky OR of everything below.
    function automatic logic [WIDTH-1:0] RoundPack
    (
        input logic                       sign,
        input logic signed [EXP_BITS+1:0] exponent_in,
        input logic        [FRAC_BITS:0]  mantissa,
        input logic                       g,
        input logic                       r,
        input logic                       s,
        input round_mode_t                mode_in
    );
        logic        [FRAC_BITS+3:0] m;     // {mantissa, g, r, s}
        logic signed [EXP_BITS+1:0]  e;
        logic        [FRAC_BITS+1:0] q;
        logic                        round_bit;
        logic                        sticky;
        logic                        round_up;
        logic                        to_inf;
        logic signed [EXP_BITS+2:0]  shift; // right shift into the subnormal range

        m = {mantissa, g, r, s};
        e = exponent_in;

        // Normalise left (cancellation / subnormal operands), stopping at
        // the minimum normal exponent. Shift by 16/8/4/2/1 (32 first for
        // double) when the top k bits are zero and the exponent stays >= 1;
        // m[0] is sticky and stays in place.
        for (int k = 2**($clog2(FRAC_BITS + 3) - 1); k >= 1; k = k / 2)
        begin
            if (((m[FRAC_BITS+3:1] >> (FRAC_BITS + 3 - k)) == '0) && (e > k))
            begin
                m = {m[FRAC_BITS+3:1] << k, m[0]};
                e = e - k;
            end
        end

        // Denormalise right below the minimum normal exponent; shifted-out
        // bits collapse into sticky.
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
        case (mode_in)
            RTZ: round_up = 1'b0;
            RDN: round_up = (round_bit | sticky) && sign;
            RUP: round_up = (round_bit | sticky) && !sign;
            RMM: round_up = round_bit;
            default: round_up = round_bit && (sticky || m[3]);   // RNE
        endcase

        q = {1'b0, m[FRAC_BITS+3:3]} + round_up;
        if (q[FRAC_BITS+1])
        begin
            q = q >> 1;
            e = e + 1'b1;
        end

        // Overflow goes to infinity unless the mode rounds toward zero.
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

        if (!q[FRAC_BITS])
        begin
            RoundPack = {sign, {EXP_BITS{1'b0}}, q[FRAC_BITS-1:0]};          // subnormal
        end
        else if (e >= (2**EXP_BITS - 1))
        begin
            if (to_inf)
            begin
                RoundPack = {sign, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};  // infinity
            end
            else
            begin
                RoundPack = {sign, {(EXP_BITS-1){1'b1}}, 1'b0, {FRAC_BITS{1'b1}}}; // max finite
            end
        end
        else
        begin
            RoundPack = {sign, e[EXP_BITS-1:0], q[FRAC_BITS-1:0]};
        end
    endfunction: RoundPack

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            a_reg <= '0;
            b_reg <= '0;
            round_mode_reg <= RNE;
            state_reg <= INIT_DIV;
            SignA_reg <= 1'b0;
            SignB_reg <= 1'b0;
            SignRes_reg <= 1'b0;
            AIsZero_reg <= 1'b0;
            BIsZero_reg <= 1'b0;
            AIsInf_reg <= 1'b0;
            BIsInf_reg <= 1'b0;
            AIsNan_reg <= 1'b0;
            BIsNan_reg <= 1'b0;
            AIsSub_reg <= 1'b0;
            BIsSub_reg <= 1'b0;
            ExpA_reg <= '0;
            ExpB_reg <= '0;
            ExpDiff_reg <= '0;
            MantA_reg <= '0;
            MantB_reg <= '0;
            DividerStart_reg <= 1'b0;
            Overflow_reg <= 1'b0;
            Underflow_reg <= 1'b0;
            NaN_reg <= 1'b0;
            Inf_reg <= 1'b0;
            Zero_reg <= 1'b0;
            Invalid_reg <= 1'b0;
            result_reg <= '0;
        end
        else
        begin
            a_reg <= a_next;
            b_reg <= b_next;
            round_mode_reg <= round_mode_next;
            state_reg <= state_next;
            SignA_reg <= SignA_next;
            SignB_reg <= SignB_next;
            SignRes_reg <= SignRes_next;
            AIsZero_reg <= AIsZero_next;
            BIsZero_reg <= BIsZero_next;
            AIsInf_reg <= AIsInf_next;
            BIsInf_reg <= BIsInf_next;
            AIsNan_reg <= AIsNan_next;
            BIsNan_reg <= BIsNan_next;
            AIsSub_reg <= AIsSub_next;
            BIsSub_reg <= BIsSub_next;
            ExpA_reg <= ExpA_next;
            ExpB_reg <= ExpB_next;
            ExpDiff_reg <= ExpDiff_next;
            MantA_reg <= MantA_next;
            MantB_reg <= MantB_next;
            DividerStart_reg <= DividerStart_next;
            Overflow_reg <= Overflow_next;
            Underflow_reg <= Underflow_next;
            NaN_reg <= NaN_next;
            Inf_reg <= Inf_next;
            Zero_reg <= Zero_next;
            Invalid_reg <= Invalid_next;
            result_reg <= result_next;
        end
    end

    // IEEE 754 fields of the operands (Sign, Exponent, Fraction)
    logic                 SignA, SignB;
    logic [EXP_BITS-1:0]  ExpA, ExpB;
    logic [FRAC_BITS-1:0] FracA, FracB;

    always_comb
    begin
        SignA = a_reg[WIDTH-1];
        ExpA  = a_reg[WIDTH-2 -: EXP_BITS];
        FracA = a_reg[FRAC_BITS-1:0];
        SignB = b_reg[WIDTH-1];
        ExpB  = b_reg[WIDTH-2 -: EXP_BITS];
        FracB = b_reg[FRAC_BITS-1:0];
    end

    always_comb
    begin: comb
        logic [3:0]           class_a;
        logic [3:0]           class_b;
        logic [WIDTH-1:0]     rounded_result;
        logic [3:0]           result_class;
        logic [EXP_BITS-1:0]  RoundedExp;
        logic [FRAC_BITS-1:0] RoundedFrac;

        a_next = a_reg;
        b_next = b_reg;
        round_mode_next = round_mode_reg;
        state_next = state_reg;
        SignA_next = SignA_reg;
        SignB_next = SignB_reg;
        SignRes_next = SignRes_reg;
        AIsZero_next = AIsZero_reg;
        BIsZero_next = BIsZero_reg;
        AIsInf_next = AIsInf_reg;
        BIsInf_next = BIsInf_reg;
        AIsNan_next = AIsNan_reg;
        BIsNan_next = BIsNan_reg;
        AIsSub_next = AIsSub_reg;
        BIsSub_next = BIsSub_reg;
        ExpA_next = ExpA_reg;
        ExpB_next = ExpB_reg;
        ExpDiff_next = ExpDiff_reg;
        MantA_next = MantA_reg;
        MantB_next = MantB_reg;
        DividerStart_next = 1'b0;
        Overflow_next = Overflow_reg;
        Underflow_next = Underflow_reg;
        NaN_next = NaN_reg;
        Inf_next = Inf_reg;
        Zero_next = Zero_reg;
        Invalid_next = Invalid_reg;
        result_next = result_reg;

        class_a = '0;
        class_b = '0;
        rounded_result = '0;
        RoundedExp = '0;
        RoundedFrac = '0;
        result_class = '0;

        busy = (state_reg != IDLE_DIV) && (state_reg != DONE_DIV);
        done = (state_reg == DONE_DIV);
        result = result_reg;
        Overflow = Overflow_reg;
        Underflow = Underflow_reg;
        NaN = NaN_reg;
        Inf = Inf_reg;
        Zero = Zero_reg;
        invalid = Invalid_reg;

        case (state_reg)
            INIT_DIV:
            begin
                state_next = IDLE_DIV;
                Overflow_next = 1'b0;
                Underflow_next = 1'b0;
                NaN_next = 1'b0;
                Inf_next = 1'b0;
                Zero_next = 1'b0;
                Invalid_next = 1'b0;
                result_next = '0;
                busy = 1'b0;
                done = 1'b0;
            end

            IDLE_DIV:
            begin
                Overflow_next = 1'b0;
                Underflow_next = 1'b0;
                NaN_next = 1'b0;
                Inf_next = 1'b0;
                Zero_next = 1'b0;
                Invalid_next = 1'b0;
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
                SignA_next = SignA;
                SignB_next = SignB;
                SignRes_next = SignA ^ SignB;
                ExpA_next = $signed({2'b00, ExpA});
                ExpB_next = $signed({2'b00, ExpB});
                class_a = classify_value(ExpA, FracA);
                class_b = classify_value(ExpB, FracB);
                {AIsSub_next, AIsNan_next, AIsInf_next, AIsZero_next} = class_a;
                {BIsSub_next, BIsNan_next, BIsInf_next, BIsZero_next} = class_b;

                if (class_a[2] || class_b[2])
                begin
                    result_next = 32'h7FC0_0000;
                    NaN_next = 1'b1;
                    Invalid_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else if ((class_a[0] && class_b[0]) || (class_a[1] && class_b[1]))
                begin
                    result_next = 32'h7FC0_0000;
                    NaN_next = 1'b1;
                    Invalid_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (!class_a[2] && !class_a[1] && !class_a[0] && class_b[0])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
                    Inf_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (class_a[0] && !class_b[0])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}};
                    Zero_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (class_a[1] && !class_b[1])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
                    Inf_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else if (!class_a[1] && class_b[1])
                begin
                    result_next = {SignA ^ SignB, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}};
                    Zero_next = 1'b1;
                    state_next = DONE_DIV;
                end
                else
                begin
                    if (class_a[3])
                    begin
                        MantA_next = {FracA, 1'b0} << LeadZeroCountA;
                        ExpA_next = -$signed({1'b0, LeadZeroCountA});   // zero-extend: the count is unsigned
                    end
                    else
                    begin
                        MantA_next = {1'b1, FracA};
                    end

                    if (class_b[3])
                    begin
                        MantB_next = {FracB, 1'b0} << LeadZeroCountB;
                        ExpB_next = -$signed({1'b0, LeadZeroCountB});   // zero-extend: the count is unsigned
                    end
                    else
                    begin
                        MantB_next = {1'b1, FracB};
                    end

                    if ({2'b00, ExpA} == '0 && !class_a[3])
                    begin
                        ExpA_next = 1;
                    end
                    if ({2'b00, ExpB} == '0 && !class_b[3])
                    begin
                        ExpB_next = 1;
                    end

                    ExpDiff_next = ExpA_next - ExpB_next + BIAS;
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
                // RoundPack normalises a quotient < 1 and handles subnormal
                // results.
                rounded_result = RoundPack(SignRes_reg, ExpDiff_reg, DividerMantRes,
                                           DividerGuard, DividerRound, DividerSticky, round_mode_reg);
                RoundedExp  = rounded_result[WIDTH-2 -: EXP_BITS];
                RoundedFrac = rounded_result[FRAC_BITS-1:0];
                result_class = classify_value(RoundedExp, RoundedFrac);
                result_next = rounded_result;
                NaN_next = result_class[2];
                Inf_next = result_class[1];
                Zero_next = result_class[0];
                if((RoundedExp == '0) && (RoundedFrac == '0))
                begin
                    Underflow_next = 1'b1;
                end
                else
                begin                    
                    Underflow_next = 1'b0;
                end
                Overflow_next = (&RoundedExp) && !result_class[2] && !result_class[0];
                Invalid_next = 1'b0;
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
        .busy(DividerBusy),
        .done(DividerDone),
        .quotient(DividerMantRes),
        .guard(DividerGuard),
        .round(DividerRound),
        .sticky(DividerSticky)
    );

endmodule: flp_div

module non_restoring_divider_seq
#(
    parameter int FRAC_BITS = 23,
    parameter int EXTRA     = 3,
    parameter int STAGES    = 4
)(
    input  logic               clk,
    input  logic               rst,
    input  logic               start,
    input  logic [FRAC_BITS:0] dividend,
    input  logic [FRAC_BITS:0] divisor,
    output logic               busy,
    output logic               done,
    output logic [FRAC_BITS:0] quotient,
    output logic               guard,
    output logic               round,
    output logic               sticky
);


    localparam int TOTAL_ITERS     = FRAC_BITS + EXTRA + 1;
    localparam int ITER_BITS       = (TOTAL_ITERS > 1) ? $clog2(TOTAL_ITERS + 1) : 1;
    localparam int ITERS_PER_CYCLE = (TOTAL_ITERS + STAGES - 1) / STAGES;

    logic                            busy_reg, busy_next;
    logic                            done_reg, done_next;
    logic        [FRAC_BITS:0]       dividend_reg, dividend_next;
    logic        [FRAC_BITS:0]       divisor_reg, divisor_next;
    logic signed [FRAC_BITS+2:0]     a_reg, a_next;
    logic signed [FRAC_BITS+2:0]     m_reg, m_next;
    logic        [FRAC_BITS+EXTRA:0] q_reg, q_next;
    logic        [ITER_BITS-1:0]     iter_reg, iter_next;
    logic        [FRAC_BITS:0]       quotient_reg, quotient_next;
    logic                            guard_reg, guard_next;
    logic                            round_reg, round_next;
    logic                            sticky_reg, sticky_next;

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            busy_reg <= 1'b0;
            done_reg <= 1'b0;
            dividend_reg <= '0;
            divisor_reg <= '0;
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
            dividend_reg <= dividend_next;
            divisor_reg <= divisor_next;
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

    always_comb
    begin: comb
        logic signed [FRAC_BITS+2:0]     a_work;
        logic signed [FRAC_BITS+2:0]     a_next_work;
        logic        [FRAC_BITS+EXTRA:0] q_work;
        logic        [ITER_BITS-1:0]     iter_work;

        busy_next = busy_reg;
        done_next = 1'b0;
        dividend_next = dividend_reg;
        divisor_next = divisor_reg;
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
            dividend_next = dividend;
            divisor_next = divisor;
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

    always_comb
    begin
        busy = busy_reg;
        done = done_reg;
        quotient = quotient_reg;
        guard = guard_reg;
        round = round_reg;
        sticky = sticky_reg;
    end

endmodule: non_restoring_divider_seq

import shared_pkg::*;

// Instantiated in execute_stage as FPU and in flp_top as DUT.
module risc_fpu #(
    parameter flp_t PRECISION   = DOUBLE,
    parameter int   STAGES      = 4,
    parameter int   DATA_WIDTH  = 32,
    localparam int  WIDTH       = (PRECISION == SINGLE) ? 32 : 64
)(
    input  logic clk,
    input  logic rst,

    input  logic valid,
    input  logic hold,
    input  logic [WIDTH-1:0] InA,
    input  logic [WIDTH-1:0] InB,
    input  logic [WIDTH-1:0] InC,
    input  logic [DATA_WIDTH-1:0] IntA,

    input  flp_t Fmt,
    input  round_mode_t round_mode,
    input  fpu_operation_t operation,

    output logic busy,
    output logic done,
    output fflags_t Fflags,

    output logic [WIDTH-1:0] Result,
    output logic [DATA_WIDTH-1:0] IntResult
);


    localparam int EXP_BITS     = (PRECISION == SINGLE) ? 8  : 11;
    localparam int FRAC_BITS    = (PRECISION == SINGLE) ? 23 : 52;
    localparam int BIAS         = (PRECISION == SINGLE) ? 127: 1023;
    localparam logic [WIDTH-1:0] CanonicalNaN = {1'b0, {EXP_BITS{1'b1}}, 1'b1, {(FRAC_BITS-1){1'b0}}};
    localparam logic [WIDTH-1:0] ONE = {1'b0, EXP_BITS'(BIAS), {FRAC_BITS{1'b0}}};

    logic [WIDTH-1:0] InFmaA, InFmaB, InFmaC;
    logic [WIDTH-1:0] ResultFma, ResultDiv;
    logic [WIDTH-1:0] OperandA, OperandB, OperandC;
    logic [31:0] RawA;
    flp_t FmtReg;
    round_mode_t WorkMode;
    logic [63:0] RoundInput, FinalResult;
    fflags_t FinalFlags;
    logic IntDest;
    logic [WIDTH-1:0] InA_reg, InB_reg, InC_reg;
    logic [DATA_WIDTH-1:0] IntA_reg;
    logic [WIDTH-1:0] Result_reg, Result_selected;
    logic [DATA_WIDTH-1:0] IntResult_reg, IntResult_selected;

    logic NegProduct, NegAddend, NoAddend;
    logic UseFma;
    logic UseDiv;
    logic UseSqrt;

    fflags_t FflagsFma, FflagsDiv;
    fflags_t Fflags_reg, Fflags_selected;
    logic Subnormal;
    logic FmaBusy, FmaDone;
    logic DivBusy, DivDone;
    logic req_valid_reg, req_accept, req_complete, req_uses_module, modules_busy;
    logic done_reg;
    logic ClassNaN, ClassInf, ClassZero;
    logic ANaN, BNaN;
    logic ASNaN, BSNaN;
    logic ASign, BSign;
    logic [EXP_BITS-1:0] AExponent, BExponent;
    logic [FRAC_BITS-1:0] AFraction, BFraction;
    logic [DATA_WIDTH+1:0] IntegerConversion;
    logic [64:0] FloatConversion;
    logic [36:0] NarrowResult;
    logic [63:0] StageReg;
    logic StageNx, StageValid;
    logic SignedConversion, LongConversion;
    round_mode_t round_mode_reg;
    fpu_operation_t operation_reg;

    // Converts a float to an integer with the given rounding mode and returns {overflow, inexact, value}.
    function automatic logic [DATA_WIDTH+1:0] FloatToInt
    (
        input  logic [WIDTH-1:0] float_in,
        input  logic IsSigned,
        input  logic IsLong,
        input round_mode_t round
    );
        logic sign;
        logic [EXP_BITS-1:0] exponent;
        logic [FRAC_BITS-1:0] fraction;
        logic [FRAC_BITS:0] mantissa;
        int exp_unbiased;
        int shift;
        int target_bits;
        logic [DATA_WIDTH:0] magnitude;
        logic [DATA_WIDTH:0] limit;
        logic [DATA_WIDTH-1:0] pos_max;
        logic [DATA_WIDTH-1:0] value;
        logic guard_bit;
        logic sticky_bit;
        logic round_increment;
        logic nan;
        logic inf;
        logic overflow;
        logic inexact;

        sign     = float_in[WIDTH-1];
        exponent = float_in[WIDTH-2 -: EXP_BITS];
        fraction = float_in[FRAC_BITS-1:0];
        mantissa = {(exponent != 0), fraction};
        nan      = (exponent == {EXP_BITS{1'b1}}) && (|fraction);
        inf      = (exponent == {EXP_BITS{1'b1}}) && !(|fraction);
        if(exponent == 0)
            exp_unbiased = 1 - BIAS;
        else
            exp_unbiased = int'(exponent) - BIAS;
        if(IsLong)
            target_bits = 64;
        else
            target_bits = 32;
        magnitude = '0;
        guard_bit = 1'b0;
        sticky_bit = 1'b0;
        round_increment = 1'b0;
        pos_max = {DATA_WIDTH{1'b1}} >> (DATA_WIDTH - target_bits + 1);
        overflow = nan || inf || (exp_unbiased >= target_bits);

        if(!overflow)
        begin
            shift = FRAC_BITS - exp_unbiased;
            if(shift <= 0)
            begin
                magnitude = (DATA_WIDTH+1)'(mantissa) << (-shift);
            end
            else if(shift > FRAC_BITS + 1)
            begin
                sticky_bit = |mantissa;
            end
            else
            begin
                magnitude = (DATA_WIDTH+1)'(mantissa >> shift);
                guard_bit = mantissa[shift-1];
                for(int i = 0; i < FRAC_BITS + 1; i++)
                    if(i < shift - 1)
                        sticky_bit |= mantissa[i];
            end

            // Selects the round-up increment of the rounding mode from the guard and sticky bits.
            case(round)
                RTZ:     round_increment = 1'b0;
                RDN:     round_increment = sign && (guard_bit || sticky_bit);
                RUP:     round_increment = !sign && (guard_bit || sticky_bit);
                RMM:     round_increment = guard_bit;
                default: round_increment = guard_bit && (sticky_bit || magnitude[0]);
            endcase
            magnitude = magnitude + round_increment;

            if(IsSigned)
            begin
                limit = {1'b0, pos_max};
                if(sign)
                    limit = limit + 1'b1;
            end
            else
            begin
                limit = {1'b0, {DATA_WIDTH{1'b1}} >> (DATA_WIDTH - target_bits)};
                if(sign)
                    limit = '0;
            end
            overflow = magnitude > limit;
        end

        inexact = !overflow && (guard_bit || sticky_bit);

        if(overflow)
        begin
            if(IsSigned)
            begin
                if(sign && !nan)
                    value = ~pos_max;
                else
                    value = pos_max;
            end
            else
            begin
                if(sign && !nan)
                    value = '0;
                else
                    value = '1;
            end
        end
        else if(sign)
        begin
            value = -magnitude[DATA_WIDTH-1:0];
        end
        else
        begin
            value = magnitude[DATA_WIDTH-1:0];
        end

        if(!IsLong)
            value = DATA_WIDTH'(signed'(value[31:0]));

        return {overflow, inexact, value};
    endfunction: FloatToInt

    // Converts an integer to a float rounded once with the given mode and returns {inexact, sign, exponent, fraction}.
    function automatic logic [WIDTH:0] IntToFloat
    (
        input  logic [DATA_WIDTH-1:0] int_in,
        input  logic IsSigned,
        input  logic IsLong,
        input  round_mode_t round
    );
        logic sign;
        logic [DATA_WIDTH-1:0] source;
        logic [DATA_WIDTH-1:0] abs_val;
        logic [EXP_BITS-1:0] exponent;
        logic [FRAC_BITS+1:0] significand;
        int msb_index;
        int shift;
        logic guard_bit;
        logic sticky_bit;
        logic round_increment;

        source = int_in;
        if(!IsLong)
        begin
            if(IsSigned)
                source = DATA_WIDTH'(signed'(int_in[31:0]));
            else
                source = DATA_WIDTH'(int_in[31:0]);
        end
        sign    = IsSigned && source[DATA_WIDTH-1];
        if(sign)
            abs_val = -source;
        else
            abs_val = source;
        guard_bit = 1'b0;
        sticky_bit = 1'b0;
        round_increment = 1'b0;
        msb_index = 0;

        if(abs_val == 0)
            return '0;

        for(int i = 0; i < DATA_WIDTH; i++)
            if(abs_val[i])
                msb_index = i;
        exponent = EXP_BITS'(msb_index + BIAS);
        shift = msb_index - FRAC_BITS;
        if(shift <= 0)
        begin
            significand = (FRAC_BITS+2)'(abs_val) << (-shift);
        end
        else
        begin
            significand = (FRAC_BITS+2)'(abs_val >> shift);
            guard_bit = abs_val[shift-1];
            for(int i = 0; i < DATA_WIDTH; i++)
                if(i < shift - 1)
                    sticky_bit |= abs_val[i];
        end

        // Selects the round-up increment of the rounding mode from the guard and sticky bits.
        case(round)
            RTZ:     round_increment = 1'b0;
            RDN:     round_increment = sign && (guard_bit || sticky_bit);
            RUP:     round_increment = !sign && (guard_bit || sticky_bit);
            RMM:     round_increment = guard_bit;
            default: round_increment = guard_bit && (sticky_bit || significand[0]);
        endcase
        significand = significand + round_increment;
        if(significand[FRAC_BITS+1])
        begin
            significand = significand >> 1;
            exponent = exponent + 1'b1;
        end
        return {(guard_bit || sticky_bit), sign, exponent, significand[FRAC_BITS-1:0]};
    endfunction: IntToFloat

    // Rounds a significand right by Shift bits and returns {Inexact, Quotient}.
    function automatic logic [25:0] RoundShift
    (
        input  logic [52:0] Significand,
        input  int Shift,
        input  logic Sign,
        input  round_mode_t round
    );
        logic [24:0] Quotient;
        logic Guard;
        logic Sticky;
        logic Increment;

        Quotient = '0;
        Guard = 1'b0;
        Sticky = 1'b0;
        if(Shift > 53)
        begin
            Sticky = |Significand;
        end
        else
        begin
            Quotient = 25'(Significand >> Shift);
            Guard = Significand[Shift-1];
            for(int i = 0; i < 52; i++)
                if(i < Shift - 1)
                    Sticky |= Significand[i];
        end

        // Selects the increment rule of the rounding mode.
        case(round)
            RTZ:     Increment = 1'b0;
            RDN:     Increment = Sign && (Guard || Sticky);
            RUP:     Increment = !Sign && (Guard || Sticky);
            RMM:     Increment = Guard;
            default: Increment = Guard && (Sticky || Quotient[0]);
        endcase
        Quotient = Quotient + Increment;
        return {(Guard || Sticky), Quotient};
    endfunction: RoundShift

    // Rounds binary64 to binary32 once and returns {Fflags, binary32}.
    function automatic logic [36:0] DoubleToSingle
    (
        input  logic [63:0] DoubleIn,
        input  round_mode_t round
    );
        logic Sign;
        logic [10:0] Exponent;
        logic [51:0] Fraction;
        logic [52:0] Significand;
        logic [25:0] Rounded;
        logic [25:0] RoundedWide;
        logic [39:0] Field;
        logic [31:0] Single;
        logic [31:0] LargestFinite;
        fflags_t Flags;
        int UnbiasedExponent;
        int Shift;
        int ExponentBase;
        logic Tiny;

        Sign        = DoubleIn[63];
        Exponent    = DoubleIn[62:52];
        Fraction    = DoubleIn[51:0];
        Significand = {(Exponent != 0), Fraction};
        Flags = '0;
        Single = '0;
        LargestFinite = {Sign, 8'hFE, 23'h7FFFFF};

        if(Exponent == 11'h7FF)
        begin
            if(|Fraction)
            begin
                Single = 32'h7FC00000;
                Flags.NV = !Fraction[51];
            end
            else
            begin
                Single = {Sign, 8'hFF, 23'h0};
            end
        end
        else if(Significand == 0)
        begin
            Single = {Sign, 31'h0};
        end
        else
        begin
            if(Exponent == 0)
                UnbiasedExponent = -1022;
            else
                UnbiasedExponent = int'(Exponent) - 1023;
            Shift = 29;
            ExponentBase = UnbiasedExponent + 126;
            if(UnbiasedExponent < -126)
            begin
                Shift = 29 + (-126 - UnbiasedExponent);
                ExponentBase = 0;
            end
            Rounded = RoundShift(Significand, Shift, Sign, round);
            Field = 40'(ExponentBase) << 23;
            Field = Field + 40'(Rounded[24:0]);

            if(Field >= 40'h007F800000)
            begin
                Flags.OF = 1'b1;
                Flags.NX = 1'b1;
                Single = {Sign, 8'hFF, 23'h0};
                // Selects infinity or the largest finite value on overflow.
                case(round)
                    RTZ:     Single = LargestFinite;
                    RDN:     if(!Sign)
                                 Single = LargestFinite;
                    RUP:     if(Sign)
                                 Single = LargestFinite;
                    default: ;
                endcase
            end
            else
            begin
                Single = {Sign, Field[30:0]};
                Flags.NX = Rounded[25];
                Tiny = UnbiasedExponent < -126;
                if(UnbiasedExponent == -127)
                begin
                    RoundedWide = RoundShift(Significand, 29, Sign, round);
                    if(RoundedWide == {1'b1, 25'h1000000})
                        Tiny = 1'b0;
                end
                Flags.UF = Tiny && Rounded[25];
            end
        end
        return {Flags, Single};
    endfunction: DoubleToSingle

    // Unboxes an S operand, with the canonical NaN for an improperly boxed value.
    function automatic logic [31:0] Unbox(input logic [63:0] Value);
        if (&Value[63:32])
            return Value[31:0];
        return 32'h7FC00000;
    endfunction

    // Widens binary32 to binary64 exactly and keeps signaling NaNs signaling.
    function automatic logic [63:0] Widen(input logic [31:0] SingleIn);
        logic Sign;
        logic [7:0] Exponent;
        logic [22:0] Fraction;
        logic [51:0] Normalized;
        logic [63:0] Double;
        int Leading;

        Sign     = SingleIn[31];
        Exponent = SingleIn[30:23];
        Fraction = SingleIn[22:0];
        Double = '0;
        Leading = 0;

        if(Exponent == 8'hFF)
        begin
            Double = {Sign, 11'h7FF, Fraction, 29'b0};
        end
        else if(Exponent == 0)
        begin
            if(Fraction != 0)
            begin
                for(int i = 0; i < 23; i++)
                    if(Fraction[i])
                        Leading = i;
                Normalized = 52'(Fraction) << (52 - Leading);
                Double = {Sign, 11'(Leading + 874), Normalized};
            end
            else
            begin
                Double = {Sign, 63'h0};
            end
        end
        else
        begin
            Double = {Sign, 11'(int'(Exponent) + 896), Fraction, 29'h0};
        end
        return Double;
    endfunction: Widen

    // Returns the IEEE ordered less-than of two non-NaN operands, treating -0 and +0 as equal.
    function automatic logic FpLess(input logic [WIDTH-1:0] a, input logic [WIDTH-1:0] b);
        if((a[WIDTH-2:0] == 0) && (b[WIDTH-2:0] == 0))
            return 1'b0;
        if(a[WIDTH-1] != b[WIDTH-1])
            return a[WIDTH-1];
        if(a[WIDTH-1])
            return a[WIDTH-2:0] > b[WIDTH-2:0];
        return a[WIDTH-2:0] < b[WIDTH-2:0];
    endfunction: FpLess

    // Orders FMIN and FMAX operands like FpLess but with -0 below +0.
    function automatic logic FpLessSignedZero(input logic [WIDTH-1:0] a, input logic [WIDTH-1:0] b);
        if((a[WIDTH-2:0] == 0) && (b[WIDTH-2:0] == 0))
            return a[WIDTH-1] && !b[WIDTH-1];
        return FpLess(a, b);
    endfunction: FpLessSignedZero

    // FCVT.D.S has an S source even though its destination is D.
    always_comb
    begin
        OperandA = InA;
        OperandB = InB;
        OperandC = InC;
        if ((Fmt == SINGLE && operation != FCVT_S_D) || operation == FCVT_D_S)
            OperandA = Widen(Unbox(InA));
        if (Fmt == SINGLE)
        begin
            OperandB = Widen(Unbox(InB));
            OperandC = Widen(Unbox(InC));
        end
    end

    // Capture the format once and retain a completed result under backpressure.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            FmtReg <= SINGLE;
            RawA <= '0;
            InA_reg <= '0;
            InB_reg <= '0;
            InC_reg <= '0;
            IntA_reg <= '0;
            round_mode_reg <= RNE;
            operation_reg <= FADD_S;
            req_valid_reg <= 1'b0;
            done_reg <= 1'b0;
            Fflags_reg <= '0;
            Result_reg <= '0;
            IntResult_reg <= '0;
        end
        else
        begin
            if (req_accept)
            begin
                FmtReg <= Fmt;
                RawA <= Unbox(InA);
                if (operation == FMV_X_S)
                    RawA <= InA[31:0];
                InA_reg <= OperandA;
                InB_reg <= OperandB;
                InC_reg <= OperandC;
                IntA_reg <= IntA;
                round_mode_reg <= round_mode;
                operation_reg <= operation;
                req_valid_reg <= 1'b1;
                done_reg <= 1'b0;
            end
            else if (req_complete)
            begin
                Result_reg <= FinalResult;
                IntResult_reg <= IntResult_selected;
                Fflags_reg <= FinalFlags;
                done_reg <= 1'b1;
                req_valid_reg <= 1'b0;
            end
            else if(done_reg && !hold)
            begin
                done_reg <= 1'b0;
                InA_reg <= '0;
                InB_reg <= '0;
                InC_reg <= '0;
                IntA_reg <= '0;
                round_mode_reg <= RNE;
                operation_reg <= FADD_S;
                Result_reg <= '0;
                IntResult_reg <= '0;
                Fflags_reg <= '0;
            end
        end
    end

    // Split the latched operands into sign, exponent and fraction.
    always_comb
    begin
        ASign     = InA_reg[WIDTH-1];
        AExponent = InA_reg[WIDTH-2 -: EXP_BITS];
        AFraction = InA_reg[FRAC_BITS-1:0];
        BSign     = InB_reg[WIDTH-1];
        BExponent = InB_reg[WIDTH-2 -: EXP_BITS];
        BFraction = InB_reg[FRAC_BITS-1:0];
    end

    // Share integer conversions across sign, integer width and FP precision.
    always_comb
    begin
        SignedConversion = operation_reg inside {FCVT_W_S, FCVT_L_S, FCVT_S_W, FCVT_S_L};
        LongConversion = (DATA_WIDTH == 64) && (operation_reg inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU});
        WorkMode = round_mode_reg;
        if (FmtReg == SINGLE)
            WorkMode = RTZ;
        IntegerConversion = FloatToInt(InA_reg, SignedConversion, LongConversion, round_mode_reg);
        FloatConversion = IntToFloat(IntA_reg, SignedConversion, LongConversion, WorkMode);
    end

    // Separate conversion from narrowing: a short operation completes in its second cycle.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            StageReg <= '0;
            StageNx <= 1'b0;
            StageValid <= 1'b0;
        end
        else
        begin
            StageReg <= Result_selected;
            StageNx <= Fflags_selected.NX;
            StageValid <= req_valid_reg && !req_uses_module && !StageValid;
        end
    end

    // Route the latched operation to one functional unit.
    always_comb
    begin
        InFmaA      = '0;
        InFmaB      = '0;
        InFmaC      = '0;
        NegProduct  = 1'b0;
        NegAddend   = 1'b0;
        NoAddend    = 1'b0;
        ClassNaN    = 1'b0;
        ClassInf    = 1'b0;
        ClassZero   = 1'b0;
        Subnormal   = 1'b0;
        UseFma = 1'b0;
        UseDiv = 1'b0;
        UseSqrt = 1'b0;
        Result_selected = '0;
        IntResult_selected = '0;
        Fflags_selected = '0;
        req_uses_module = 1'b0;
        ANaN = (AExponent == {EXP_BITS{1'b1}}) && (|AFraction);
        BNaN = (BExponent == {EXP_BITS{1'b1}}) && (|BFraction);
        ASNaN = ANaN && !AFraction[FRAC_BITS-1];
        BSNaN = BNaN && !BFraction[FRAC_BITS-1];

        // Routes each latched operation to its functional unit inputs and selects its result and flags.
        case(operation_reg)
                FADD_S:
                begin
                    InFmaA          = InA_reg;
                    InFmaB          = ONE;
                    InFmaC          = InB_reg;
                    UseFma          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsFma;
                    Result_selected = ResultFma;
                end
                FSUB_S:
                begin
                    InFmaA          = InA_reg;
                    InFmaB          = ONE;
                    InFmaC          = InB_reg;
                    NegAddend       = 1'b1;
                    UseFma          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsFma;
                    Result_selected = ResultFma;
                end
                FMUL_S:
                begin
                    InFmaA          = InA_reg;
                    InFmaB          = InB_reg;
                    NoAddend        = 1'b1;
                    UseFma          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsFma;
                    Result_selected = ResultFma;
                end
                FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S:
                begin
                    InFmaA          = InA_reg;
                    InFmaB          = InB_reg;
                    InFmaC          = InC_reg;
                    NegProduct      = (operation_reg == FNMSUB_S) || (operation_reg == FNMADD_S);
                    NegAddend       = (operation_reg == FMSUB_S) || (operation_reg == FNMADD_S);
                    UseFma          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsFma;
                    Result_selected = ResultFma;
                end
                FDIV_S:
                begin
                    UseDiv          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsDiv;
                    Result_selected = ResultDiv;
                end
                FSQRT_S:
                begin
                    UseSqrt         = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsDiv;
                    Result_selected = ResultDiv;
                end
                FSGNJ_S:
                begin
                    Result_selected = {BSign, AExponent, AFraction};
                end
                FSGNJN_S:
                begin
                    Result_selected = {~BSign, AExponent, AFraction};
                end
                FSGNJX_S:
                begin
                    Result_selected = {ASign ^ BSign, AExponent, AFraction};
                end
                FMIN_S, FMAX_S:
                begin
                    Fflags_selected.NV = ASNaN || BSNaN;
                    if(ANaN && BNaN)
                        Result_selected = CanonicalNaN;
                    else if(ANaN)
                        Result_selected = InB_reg;
                    else if(BNaN)
                        Result_selected = InA_reg;
                    else if(operation_reg == FMIN_S)
                    begin
                        if(FpLessSignedZero(InA_reg, InB_reg))
                            Result_selected = InA_reg;
                        else
                            Result_selected = InB_reg;
                    end
                    else
                    begin
                        if(FpLessSignedZero(InB_reg, InA_reg))
                            Result_selected = InA_reg;
                        else
                            Result_selected = InB_reg;
                    end
                end
                FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S:
                begin
                    IntResult_selected = IntegerConversion[DATA_WIDTH-1:0];
                    Fflags_selected.NV = IntegerConversion[DATA_WIDTH+1];
                    Fflags_selected.NX = IntegerConversion[DATA_WIDTH];
                end
                FMV_X_S:
                begin
                    IntResult_selected = DATA_WIDTH'(InA_reg);
                    if (FmtReg == SINGLE)
                        IntResult_selected = DATA_WIDTH'(signed'(RawA));
                end
                FEQ_S:
                begin
                    Fflags_selected.NV = ASNaN || BSNaN;
                    if(!ANaN && !BNaN &&
                       ((InA_reg == InB_reg) ||
                        ((InA_reg[WIDTH-2:0] == 0) && (InB_reg[WIDTH-2:0] == 0))))
                        IntResult_selected = 1;
                end
                FLT_S:
                begin
                    Fflags_selected.NV = ANaN || BNaN;
                    if(!ANaN && !BNaN && FpLess(InA_reg, InB_reg))
                        IntResult_selected = 1;
                end
                FLE_S:
                begin
                    Fflags_selected.NV = ANaN || BNaN;
                    if(!ANaN && !BNaN &&
                       (FpLess(InA_reg, InB_reg) || (InA_reg == InB_reg) ||
                        ((InA_reg[WIDTH-2:0] == 0) && (InB_reg[WIDTH-2:0] == 0))))
                        IntResult_selected = 1;
                end
                FCLASS_S:
                begin
                    if(AExponent == '0)
                    begin
                        if(AFraction == '0)
                            ClassZero = 1'b1;
                        else
                            Subnormal = 1'b1;
                    end
                    if(AExponent == {EXP_BITS{1'b1}})
                    begin
                        if(AFraction == '0)
                            ClassInf = 1'b1;
                        else
                            ClassNaN = 1'b1;
                    end
                    if (FmtReg == SINGLE)
                        Subnormal = (RawA[30:23] == 0) && (|RawA[22:0]);
                    IntResult_selected[0] = ClassInf & ASign;
                    IntResult_selected[1] = ASign && !(ClassNaN | ClassInf | ClassZero | Subnormal);
                    IntResult_selected[2] = Subnormal & ASign;
                    IntResult_selected[3] = ClassZero & ASign;
                    IntResult_selected[4] = ClassZero & !ASign;
                    IntResult_selected[5] = Subnormal & !ASign;
                    IntResult_selected[6] = !(ClassNaN | ClassInf | ClassZero | Subnormal) & !ASign;
                    IntResult_selected[7] = ClassInf & !ASign;
                    IntResult_selected[8] = ClassNaN & !AFraction[FRAC_BITS-1];
                    IntResult_selected[9] = ClassNaN & AFraction[FRAC_BITS-1];
                end
                FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU:
                begin
                    Result_selected = FloatConversion[63:0];
                    Fflags_selected.NX = FloatConversion[64];
                end
                FMV_S_X:
                begin
                    Result_selected = WIDTH'(IntA_reg);
                end
                FCVT_S_D:
                begin
                    Result_selected = InA_reg;
                end
                FCVT_D_S:
                begin
                    Result_selected = InA_reg;
                    if (ANaN)
                        Result_selected = CanonicalNaN;
                    Fflags_selected.NV = ASNaN;
                end
                default:
                begin
                    Result_selected = '0;
                end
            endcase
    end

    // Jams the discarded tail into bit zero so that an S result rounds only once.
    always_comb
    begin
        IntDest = operation_reg inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S,
                                        FMV_X_S, FEQ_S, FLT_S, FLE_S, FCLASS_S};
        RoundInput = StageReg;
        RoundInput[0] = StageReg[0] | StageNx;
        if (UseFma)
        begin
            RoundInput = ResultFma;
            RoundInput[0] = ResultFma[0] | FflagsFma.NX;
        end
        else if (UseDiv || UseSqrt)
        begin
            RoundInput = ResultDiv;
            RoundInput[0] = ResultDiv[0] | FflagsDiv.NX;
        end
        NarrowResult = DoubleToSingle(RoundInput, round_mode_reg);
        FinalResult = Result_selected;
        FinalFlags = Fflags_selected;
        if (FmtReg == SINGLE && !IntDest)
        begin
            // Sign injection and moves preserve the transferred bit pattern.
            case (operation_reg)
                FMV_S_X: FinalResult = {32'hFFFFFFFF, IntA_reg[31:0]};
                FSGNJ_S, FSGNJN_S, FSGNJX_S:
                    FinalResult = {32'hFFFFFFFF, Result_selected[63], RawA[30:0]};
                default:
                begin
                    FinalResult = {32'hFFFFFFFF, NarrowResult[31:0]};
                    FinalFlags = Fflags_selected | fflags_t'(NarrowResult[36:32]);
                end
            endcase
        end
    end

    // The sole request slot stays occupied until the response is consumed.
    always_comb
    begin
        modules_busy = FmaBusy | DivBusy;
        req_accept = valid && !req_valid_reg && !done_reg && !modules_busy;
        req_complete = 1'b0;

        if (req_valid_reg)
        begin
            if (req_uses_module)
                req_complete = (UseFma && FmaDone) || ((UseDiv || UseSqrt) && DivDone);
            else
                req_complete = StageValid;
        end
    end

    // Drive the response from its registers.
    always_comb
    begin
        busy = req_valid_reg;
        done = done_reg;
        Fflags = Fflags_reg;
        Result = Result_reg;
        IntResult = IntResult_reg;
    end

    flp_fma #(.PRECISION(PRECISION),.STAGES(STAGES)) fma_unit
    (
        .clk(clk),
        .rst(rst),
        .valid(req_valid_reg & UseFma),
        .InA(InFmaA),
        .InB(InFmaB),
        .InC(InFmaC),
        .NegProduct(NegProduct),
        .NegAddend(NegAddend),
        .NoAddend(NoAddend),
        .RoundMode(round_mode_reg),
        .Narrow(FmtReg == SINGLE),
        .busy(FmaBusy),
        .done(FmaDone),
        .Result(ResultFma),
        .Fflags(FflagsFma)
    );

    flp_divsqrt div_unit
    (
        .clk(clk),
        .rst_n(rst),
        .valid(req_valid_reg && (UseDiv || UseSqrt) && !DivBusy && !DivDone),
        .sqrt_i(UseSqrt),
        .a(InA_reg),
        .b(InB_reg),
        .rm(WorkMode),
        .busy(DivBusy),
        .done(DivDone),
        .flags(FflagsDiv),
        .result(ResultDiv)
    );

endmodule : risc_fpu

// =============================================================================
// risc_fpu.sv
// -----------------------------------------------------------------------------
// Floating-Point Unit (FPU) for RISC-V processor.
//
// Responsibilities:
//   - Execute the RV32F / RV64F floating-point instructions (single precision)
//   - Dispatch operations to appropriate functional units
//   - Convert between the FPR and the GPR (FCVT, FMV, compares, FCLASS) at XLEN = DATA_WIDTH
//   - Manage multi-cycle operations with busy/done handshake; done, Result, IntResult
//     and Fflags stay valid while hold is high (the consumer is stalled)
//   - Report the IEEE exception flags NV, DZ, OF, UF, NX (Unpriv F, fflags)
//
// Operation mapping onto flp_fma (one rounding, Unpriv F computational instructions):
//   FADD = fma(A, 1.0, B)   FSUB = fma(A, 1.0, B) with NegAddend   FMUL = fma(A, B, -) with NoAddend
//   FMADD  A*B + C          FMSUB  A*B - C (NegAddend)
//   FNMSUB -A*B + C (NegProduct)            FNMADD -A*B - C (NegProduct, NegAddend)
//
// Results: Result carries FPR destinations; IntResult carries GPR destinations (FCVT.W/WU/L/LU,
// FMV.X.W, FEQ/FLT/FLE, FCLASS). FCVT.W[U] and FMV.X.W are sign-extended to XLEN (Unpriv §20.7, §20.9).
//
// Instantiates:
//   - flp_fma: fused multiply-add (FADD, FSUB, FMUL, FMADD, FMSUB, FNMSUB, FNMADD)
//   - flp_div: Division unit
//   - flp_sqrt: Square root unit
//
// Parameters:
//   - PRECISION: SINGLE (32-bit) or DOUBLE (64-bit)
//   - STAGES: Number of pipeline stages for FPU operations
//   - DATA_WIDTH: XLEN, 32 or 64 (FCVT.L/LU and FCVT.S.L/LU are RV64 only)
// =============================================================================
import shared_pkg::*;

module risc_fpu #(
    parameter flp_t PRECISION   = SINGLE,
    parameter int   STAGES      = 4,
    parameter int   DATA_WIDTH  = 32,
    localparam int  WIDTH       = (PRECISION == SINGLE) ? 32 : 64   // FLEN; fixed by PRECISION, not overridable
)(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input  logic clk,                       // Clock signal
    input  logic rst,                       // Asynchronous reset

    // ─── Operand inputs ───────────────────────────────────────────────────────
    input  logic valid,                      // Operation valid signal
    input  logic hold,                       // Consumer stalled: keep done/Result until it takes them
    input  logic [WIDTH-1:0] InA,           // FPR operand rs1
    input  logic [WIDTH-1:0] InB,           // FPR operand rs2
    input  logic [WIDTH-1:0] InC,           // FPR operand rs3 (fused multiply-add addend)
    input  logic [DATA_WIDTH-1:0] IntA,     // GPR rs1 (FMV.W.X, FCVT.S.W/WU/L/LU)

    // ─── Control inputs ───────────────────────────────────────────────────────
    input  round_mode_t round_mode,         // Rounding mode
    input  fpu_operation_t operation,       // FPU operation type

    // ─── Status outputs ─────────────────────────────────────────────────────
    output logic busy,                       // FPU busy flag
    output logic done,                       // FPU done flag
    output fflags_t Fflags,                  // IEEE exception flags of the operation

    // ─── Result outputs ─────────────────────────────────────────────────────
    output logic [WIDTH-1:0] Result,         // FPR result
    output logic [DATA_WIDTH-1:0] IntResult  // GPR result
);


    localparam int EXP_BITS     = (PRECISION == SINGLE) ? 8  : 11;
    localparam int FRAC_BITS    = (PRECISION == SINGLE) ? 23 : 52;
    localparam int BIAS         = (PRECISION == SINGLE) ? 127: 1023;
    localparam int WIDTHBITS    = $clog2(WIDTH);
    localparam logic [WIDTH-1:0] CanonicalNaN = {1'b0, {EXP_BITS{1'b1}}, 1'b1, {(FRAC_BITS-1){1'b0}}};
    localparam logic [WIDTH-1:0] ONE = {1'b0, EXP_BITS'(BIAS), {FRAC_BITS{1'b0}}};   // +1.0

    // ─── Internal wires – operand routing ──────────────────────────────────
    logic [WIDTH-1:0] InFmaA, InFmaB, InFmaC;
    logic [WIDTH-1:0] InDivA, InDivB;
    logic [WIDTH-1:0] InSqrt;
    logic [WIDTH-1:0] ResultFma, ResultDiv, ResultSqrt;
    logic [WIDTH-1:0] InA_reg, InB_reg, InC_reg;
    logic [DATA_WIDTH-1:0] IntA_reg;
    logic [WIDTH-1:0] Result_reg, Result_selected;
    logic [DATA_WIDTH-1:0] IntResult_reg, IntResult_selected;

    logic NegProduct, NegAddend, NoAddend;
    logic UseFma;
    logic UseDiv;
    logic UseSqrt;

    fflags_t FflagsFma, FflagsDiv, FflagsSqrt;
    fflags_t Fflags_reg, Fflags_selected;
    logic Subnormal;
    logic FmaBusy, FmaDone;
    logic DivBusy, DivDone;
    logic SqrtBusy, SqrtDone;
    logic req_valid_reg, req_accept, req_complete, req_uses_module, modules_busy;
    logic done_reg;
    logic ClassNaN, ClassInf, ClassZero;
    logic ANaN, BNaN;                       // Operand is a NaN (FMIN/FMAX and compares)
    logic ASNaN, BSNaN;                     // Operand is a signaling NaN (quiet bit clear, Unpriv §20.2)
    logic ASign, BSign;                     // IEEE 754 Sign of the operands
    logic [EXP_BITS-1:0] AExponent, BExponent;   // IEEE 754 Exponent of the operands
    logic [FRAC_BITS-1:0] AFraction, BFraction;  // IEEE 754 trailing significand (Mantissa) of the operands
    logic [DATA_WIDTH+1:0] FloatToIntW, FloatToIntL, FloatToUIntW, FloatToUIntL;   // {NV, NX, value}
    logic [WIDTH:0] IntToFloatW, IntToFloatWU, IntToFloatL, IntToFloatLU;           // {NX, float}
    round_mode_t round_mode_reg;
    fpu_operation_t operation_reg;

    // Float -> integer (FCVT.W.S, FCVT.WU.S, FCVT.L.S, FCVT.LU.S). The value is rounded
    // once with guard/sticky bits in the requested mode, then saturated as the
    // Unpriv F conversion table gives: NaN and +inf/too large -> max, -inf/too
    // negative -> min (0 for the unsigned form). NV is set when the rounded value
    // is out of range or the input is NaN; NX when it is in range but inexact.
    // W results are sign-extended to DATA_WIDTH (Unpriv §20.7). Returns {NV, NX, value}.
    function automatic logic [DATA_WIDTH+1:0] FloatToInt
    (
        input  logic [WIDTH-1:0] float_in,
        input  logic IsSigned,              // 1 = signed (FCVT.W/L), 0 = unsigned (FCVT.WU/LU)
        input  logic IsLong,                // 1 = 64-bit integer (FCVT.L/LU, RV64 only)
        input round_mode_t round
    );
        logic sign;
        logic [EXP_BITS-1:0] exponent;
        logic [FRAC_BITS-1:0] fraction;
        logic [FRAC_BITS:0] mantissa;       // Including hidden bit
        int exp_unbiased;
        int shift;
        int target_bits;                    // 32 for W, 64 for L
        logic [DATA_WIDTH:0] magnitude;     // Rounded |value|, one carry bit
        logic [DATA_WIDTH:0] limit;         // Largest representable magnitude
        logic [DATA_WIDTH-1:0] pos_max;     // 2^(target_bits-1) - 1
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
            // |value| = mantissa * 2^(exp_unbiased - FRAC_BITS)
            shift = FRAC_BITS - exp_unbiased;
            if(shift <= 0)
            begin
                magnitude = (DATA_WIDTH+1)'(mantissa) << (-shift);
            end
            else if(shift > FRAC_BITS + 1)
            begin
                sticky_bit = |mantissa;                      // |value| < 0.5
            end
            else
            begin
                magnitude = (DATA_WIDTH+1)'(mantissa >> shift);
                guard_bit = mantissa[shift-1];
                for(int i = 0; i < FRAC_BITS + 1; i++)
                    if(i < shift - 1)
                        sticky_bit |= mantissa[i];
            end

            case(round)
                RTZ:     round_increment = 1'b0;
                RDN:     round_increment = sign && (guard_bit || sticky_bit);
                RUP:     round_increment = !sign && (guard_bit || sticky_bit);
                RMM:     round_increment = guard_bit;
                default: round_increment = guard_bit && (sticky_bit || magnitude[0]);
            endcase
            magnitude = magnitude + round_increment;

            // Range check after rounding (Unpriv F conversion table)
            if(IsSigned)
            begin
                limit = {1'b0, pos_max};
                if(sign)
                    limit = limit + 1'b1;                    // -2^(target_bits-1) is representable
            end
            else
            begin
                limit = {1'b0, {DATA_WIDTH{1'b1}} >> (DATA_WIDTH - target_bits)};
                if(sign)
                    limit = '0;                              // only -0 / values rounding to 0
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
            value = DATA_WIDTH'(signed'(value[31:0]));       // W results are sign-extended

        return {overflow, inexact, value};
    endfunction: FloatToInt

    // Integer -> float (FCVT.S.W, FCVT.S.WU, FCVT.S.L, FCVT.S.LU), rounded once with
    // guard/sticky bits in the requested mode. W sources come from the low 32 bits of the GPR.
    // Returns {NX, float}.
    function automatic logic [WIDTH:0] IntToFloat
    (
        input  logic [DATA_WIDTH-1:0] int_in,
        input  logic IsSigned,              // 1 = signed (FCVT.S.W/L), 0 = unsigned
        input  logic IsLong,                // 1 = 64-bit integer (RV64 only)
        input  round_mode_t round
    );
        logic sign;
        logic [DATA_WIDTH-1:0] source;
        logic [DATA_WIDTH-1:0] abs_val;
        logic [EXP_BITS-1:0] exponent;
        logic [FRAC_BITS+1:0] significand;  // Hidden bit + fraction + carry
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

        case(round)
            RTZ:     round_increment = 1'b0;
            RDN:     round_increment = sign && (guard_bit || sticky_bit);
            RUP:     round_increment = !sign && (guard_bit || sticky_bit);
            RMM:     round_increment = guard_bit;
            default: round_increment = guard_bit && (sticky_bit || significand[0]);
        endcase
        significand = significand + round_increment;
        if(significand[FRAC_BITS+1])                    // rounded up to the next power of two
        begin
            significand = significand >> 1;
            exponent = exponent + 1'b1;
        end
        return {(guard_bit || sticky_bit), sign, exponent, significand[FRAC_BITS-1:0]};
    endfunction: IntToFloat

    // IEEE ordered less-than; -0 and +0 are equal. Operands are not NaN.
    function automatic logic FpLess(input logic [WIDTH-1:0] a, input logic [WIDTH-1:0] b);
        if((a[WIDTH-2:0] == 0) && (b[WIDTH-2:0] == 0))
            return 1'b0;
        if(a[WIDTH-1] != b[WIDTH-1])
            return a[WIDTH-1];
        if(a[WIDTH-1])
            return a[WIDTH-2:0] > b[WIDTH-2:0];
        return a[WIDTH-2:0] < b[WIDTH-2:0];
    endfunction: FpLess

    // FMIN/FMAX ordering: like FpLess but -0 is below +0
    function automatic logic FpLessSignedZero(input logic [WIDTH-1:0] a, input logic [WIDTH-1:0] b);
        if((a[WIDTH-2:0] == 0) && (b[WIDTH-2:0] == 0))
            return a[WIDTH-1] && !b[WIDTH-1];
        return FpLess(a, b);
    endfunction: FpLessSignedZero

    // Classification function that returns 4-bit encoded status
    // Bit 3: is_subnormal, Bit 2: is_nan, Bit 1: is_infinity, Bit 0: is_zero
    function automatic logic [3:0] classify_value(
        input logic [EXP_BITS-1:0] exp,
        input logic [FRAC_BITS-1:0] frac
    );
        logic [3:0] classification;
        classification[0] = (exp == 0) && (frac == 0);                              // is_zero
        classification[1] = (exp == {EXP_BITS{1'b1}}) && (frac == 0);              // is_infinity
        classification[2] = (exp == {EXP_BITS{1'b1}}) && (frac != 0);              // is_nan
        classification[3] = (exp == 0) && (frac != 0);                             // is_subnormal
        return classification;
    endfunction: classify_value

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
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
                InA_reg <= InA;
                InB_reg <= InB;
                InC_reg <= InC;
                IntA_reg <= IntA;
                round_mode_reg <= round_mode;
                operation_reg <= operation;
                req_valid_reg <= 1'b1;
                done_reg <= 1'b0;
            end
            else if (req_complete)
            begin
                Result_reg <= Result_selected;
                IntResult_reg <= IntResult_selected;
                Fflags_reg <= Fflags_selected;
                done_reg <= 1'b1;
                req_valid_reg <= 1'b0;
            end
            else if(done_reg && !hold)    // Result stays until the consumer advances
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

    always_comb
    begin
        ASign     = InA_reg[WIDTH-1];
        AExponent = InA_reg[WIDTH-2 -: EXP_BITS];
        AFraction = InA_reg[FRAC_BITS-1:0];
        BSign     = InB_reg[WIDTH-1];
        BExponent = InB_reg[WIDTH-2 -: EXP_BITS];
        BFraction = InB_reg[FRAC_BITS-1:0];
    end

    always_comb
    begin
        FloatToIntW  = FloatToInt(InA_reg, 1'b1, 1'b0, round_mode_reg);
        FloatToUIntW = FloatToInt(InA_reg, 1'b0, 1'b0, round_mode_reg);
        FloatToIntL  = FloatToInt(InA_reg, 1'b1, 1'b1, round_mode_reg);
        FloatToUIntL = FloatToInt(InA_reg, 1'b0, 1'b1, round_mode_reg);
        IntToFloatW  = IntToFloat(IntA_reg, 1'b1, 1'b0, round_mode_reg);
        IntToFloatWU = IntToFloat(IntA_reg, 1'b0, 1'b0, round_mode_reg);
        IntToFloatL  = IntToFloat(IntA_reg, 1'b1, 1'b1, round_mode_reg);
        IntToFloatLU = IntToFloat(IntA_reg, 1'b0, 1'b1, round_mode_reg);
    end

    always_comb
    begin
        InFmaA      = '0;
        InFmaB      = '0;
        InFmaC      = '0;
        NegProduct  = 1'b0;
        NegAddend   = 1'b0;
        NoAddend    = 1'b0;
        InDivA      = '0;
        InDivB      = '0;
        InSqrt      = '0;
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
                    InDivA          = InA_reg;
                    InDivB          = InB_reg;
                    UseDiv          = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsDiv;
                    Result_selected = ResultDiv;
                end
                FSQRT_S:
                begin
                    InSqrt          = InA_reg;
                    UseSqrt         = 1'b1;
                    req_uses_module = 1'b1;
                    Fflags_selected = FflagsSqrt;
                    Result_selected = ResultSqrt;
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
                    // -0 < +0; one NaN operand -> the other one; two NaNs -> canonical NaN
                    Fflags_selected.NV = ASNaN || BSNaN;      // Unpriv §20.8: NV for a signaling NaN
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
                FCVT_W_S:
                begin
                    IntResult_selected = FloatToIntW[DATA_WIDTH-1:0];
                    Fflags_selected.NV = FloatToIntW[DATA_WIDTH+1];
                    Fflags_selected.NX = FloatToIntW[DATA_WIDTH];
                end
                FCVT_WU_S:
                begin
                    IntResult_selected = FloatToUIntW[DATA_WIDTH-1:0];
                    Fflags_selected.NV = FloatToUIntW[DATA_WIDTH+1];
                    Fflags_selected.NX = FloatToUIntW[DATA_WIDTH];
                end
                FCVT_L_S:
                begin
                    IntResult_selected = FloatToIntL[DATA_WIDTH-1:0];
                    Fflags_selected.NV = FloatToIntL[DATA_WIDTH+1];
                    Fflags_selected.NX = FloatToIntL[DATA_WIDTH];
                end
                FCVT_LU_S:
                begin
                    IntResult_selected = FloatToUIntL[DATA_WIDTH-1:0];
                    Fflags_selected.NV = FloatToUIntL[DATA_WIDTH+1];
                    Fflags_selected.NX = FloatToUIntL[DATA_WIDTH];
                end
                FMV_X_S:
                begin
                    IntResult_selected = DATA_WIDTH'(signed'(InA_reg[31:0]));   // Unpriv §20.9: sign-extended
                end
                FEQ_S:
                begin
                    Fflags_selected.NV = ASNaN || BSNaN;      // Unpriv §20.8: FEQ is quiet
                    if(!ANaN && !BNaN &&
                       ((InA_reg == InB_reg) ||
                        ((InA_reg[WIDTH-2:0] == 0) && (InB_reg[WIDTH-2:0] == 0))))
                        IntResult_selected = 1;
                end
                FLT_S:
                begin
                    Fflags_selected.NV = ANaN || BNaN;        // Unpriv §20.8: FLT is signaling
                    if(!ANaN && !BNaN && FpLess(InA_reg, InB_reg))
                        IntResult_selected = 1;
                end
                FLE_S:
                begin
                    Fflags_selected.NV = ANaN || BNaN;        // Unpriv §20.8: FLE is signaling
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
                    IntResult_selected[0] = ClassInf & ASign;
                    IntResult_selected[1] = ASign && !(ClassNaN | ClassInf | ClassZero | Subnormal);
                    IntResult_selected[2] = Subnormal & ASign;
                    IntResult_selected[3] = ClassZero & ASign;
                    IntResult_selected[4] = ClassZero & !ASign;
                    IntResult_selected[5] = Subnormal & !ASign;
                    IntResult_selected[6] = !(ClassNaN | ClassInf | ClassZero | Subnormal) & !ASign;
                    IntResult_selected[7] = ClassInf & !ASign;
                    IntResult_selected[8] = ClassNaN & !AFraction[FRAC_BITS-1];   // signaling NaN
                    IntResult_selected[9] = ClassNaN & AFraction[FRAC_BITS-1];    // quiet NaN
                end
                FCVT_S_W:
                begin
                    Result_selected = IntToFloatW[WIDTH-1:0];
                    Fflags_selected.NX = IntToFloatW[WIDTH];
                end
                FCVT_S_WU:
                begin
                    Result_selected = IntToFloatWU[WIDTH-1:0];
                    Fflags_selected.NX = IntToFloatWU[WIDTH];
                end
                FCVT_S_L:
                begin
                    Result_selected = IntToFloatL[WIDTH-1:0];
                    Fflags_selected.NX = IntToFloatL[WIDTH];
                end
                FCVT_S_LU:
                begin
                    Result_selected = IntToFloatLU[WIDTH-1:0];
                    Fflags_selected.NX = IntToFloatLU[WIDTH];
                end
                FMV_S_X:
                begin
                    Result_selected = WIDTH'(IntA_reg);          // Unpriv §20.9: low 32 bits, no flags
                end
                default:
                begin
                    Result_selected = '0;
                end
            endcase
    end

    always_comb
    begin
        modules_busy = FmaBusy | DivBusy | SqrtBusy;
        req_accept = valid && !req_valid_reg && !modules_busy;
        req_complete = 1'b0;

        if (req_valid_reg)
        begin
            if (req_uses_module)
                req_complete = (UseFma && FmaDone) || (UseDiv && DivDone) || (UseSqrt && SqrtDone);
            else
                req_complete = 1'b1;
        end
    end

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
        .busy(FmaBusy),
        .done(FmaDone),
        .Result(ResultFma),
        .Fflags(FflagsFma)
    );

    flp_div #(.PRECISION(PRECISION),.STAGES(STAGES)) div_unit 
    (
        .a(InDivA),
        .b(InDivB),
        .clk(clk),
        .rst(rst),
        .valid(req_valid_reg & UseDiv),
        .round_mode(round_mode_reg),
        .busy(DivBusy),
        .done(DivDone),
        .Fflags(FflagsDiv),
        .result(ResultDiv)
    );

    flp_sqrt #(.PRECISION(PRECISION),.STAGES(STAGES)) sqrt_unit 
    (
        .clk(clk),
        .rst(rst),
        .valid(req_valid_reg & UseSqrt),
        .a(InSqrt),
        .round_mode(round_mode_reg),
        .busy(SqrtBusy),
        .done(SqrtDone),
        .Fflags(FflagsSqrt),
        .result(ResultSqrt)
    );

endmodule : risc_fpu

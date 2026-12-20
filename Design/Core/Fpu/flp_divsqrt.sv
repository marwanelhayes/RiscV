import shared_pkg::*;

// Instantiated in risc_fpu as div_unit.
module flp_divsqrt (
    input  logic clk,
    input  logic rst_n,
    input  logic valid,
    input  logic sqrt_i,
    input  logic [63:0] a,
    input  logic [63:0] b,
    input  round_mode_t rm,
    output logic busy,
    output logic done,
    output fflags_t flags,
    output logic [63:0] result
);
    typedef struct packed {
        logic signed [12:0] Exponent;
        logic [52:0] Mantissa;
    } normalized_t;

    flp_div_state_t state_reg;
    normalized_t AValue, BValue;
    logic Special;
    fflags_t SpecialFlags;
    logic [63:0] SpecialResult;
    logic IsRoot, Sign;
    round_mode_t Mode;
    logic signed [12:0] Exponent;
    logic [52:0] Divisor;
    logic [109:0] Radicand;
    logic [57:0] Remainder, Candidate, Trial, Residue;
    logic [58:0] Difference;
    logic [54:0] Quotient;
    logic [5:0] Count;
    logic [63:0] PackedResult;
    fflags_t PackedFlags;

    // Splits a magnitude into an unbiased exponent and a normalized significand.
    function automatic normalized_t Normalize(input logic [62:0] Magnitude);
        normalized_t Value;
        int Shift;

        Value.Mantissa = {(|Magnitude[62:52]), Magnitude[51:0]};
        Value.Exponent = 13'(Magnitude[62:52]) - 13'd1023;
        if (Magnitude[62:52] == 0)
        begin
            Shift = 0;
            for (int i = 0; i < 52; i++)
                if (Magnitude[i])
                    Shift = 52 - i;
            Value.Mantissa = Value.Mantissa << Shift;
            Value.Exponent = 13'(-1022 - Shift);
        end
        return Value;
    endfunction

    // Decodes the operands and resolves the special cases.
    always_comb
    begin
        logic NaNA, NaNB, InfA, InfB, ZeroA, ZeroB, Invalid;
        AValue = Normalize(a[62:0]);
        BValue = Normalize(b[62:0]);
        NaNA = a[62:0] > 63'h7FF0000000000000;
        NaNB = !sqrt_i && b[62:0] > 63'h7FF0000000000000;
        InfA = a[62:0] == 63'h7FF0000000000000;
        InfB = !sqrt_i && b[62:0] == 63'h7FF0000000000000;
        ZeroA = a[62:0] == 0;
        ZeroB = !sqrt_i && b[62:0] == 0;
        Invalid = (sqrt_i && a[63] && !ZeroA && !NaNA) ||
                  (ZeroA && ZeroB) || (InfA && InfB);

        Special = 1'b1;
        SpecialFlags = '0;
        SpecialResult = {a[63] ^ (!sqrt_i && b[63]), 63'b0};
        if (NaNA || NaNB || Invalid)
        begin
            SpecialResult = 64'h7FF8000000000000;
            SpecialFlags.NV = Invalid || (NaNA && !a[51]) || (NaNB && !b[51]);
        end
        else if (InfA || ZeroB)
        begin
            SpecialResult[62:52] = '1;
            SpecialFlags.DZ = ZeroB && !InfA;
        end
        else if (!ZeroA && !InfB)
            Special = 1'b0;
    end

    // Computes one restoring digit by subtracting the divisor, or (2Q+1)^2 - (2Q)^2 for a root.
    always_comb
    begin
        Candidate = Remainder;
        Trial = 58'(Divisor);
        if (IsRoot)
        begin
            Candidate = {Remainder[55:0], Radicand[109:108]};
            Trial = {1'b0, Quotient, 2'b01};
        end
        Difference = {1'b0, Candidate} - {1'b0, Trial};
        Residue = Difference[57:0];
        if (Difference[58])
            Residue = Candidate;
        if (!IsRoot)
            Residue = Residue << 1;
    end

    // Decides the rounding increment.
    function automatic logic Increment(input logic Negative, Lsb, Guard, Sticky,
                                       input round_mode_t Round);
        // Selects the increment rule of the rounding mode.
        case (Round)
            RTZ:     return 1'b0;
            RDN:     return Negative && (Guard || Sticky);
            RUP:     return !Negative && (Guard || Sticky);
            RMM:     return Guard;
            default: return Guard && (Lsb || Sticky);
        endcase
    endfunction

    // Rounds and packs the result, with tininess judged after rounding at unbounded exponent.
    always_comb
    begin
        logic [54:0] Normal;
        logic [63:0] Field;
        logic Sticky, Tiny;
        int E, Shift;

        Normal = Quotient;
        E = int'(Exponent);
        if (!Quotient[54])
        begin
            Normal = Quotient << 1;
            E = E - 1;
        end
        Sticky = |Remainder;
        Tiny = E < -1022;
        if (E == -1023 && (&Normal[54:2]) &&
            Increment(Sign, Normal[2], Normal[1], Normal[0] || Sticky, Mode))
            Tiny = 1'b0;
        Field = '0;
        Shift = 0;
        if (E < -1022)
        begin
            Shift = -1022 - E;
            for (int i = 0; i < 55; i++)
                if (i < Shift)
                    Sticky |= Normal[i];
            Normal = Normal >> Shift;
        end
        else
            Field = 64'(E + 1022) << 52;
        Sticky |= Normal[0];
        Field = Field + 64'(Normal[54:2]) +
                64'(Increment(Sign, Normal[2], Normal[1], Sticky, Mode));
        PackedFlags = '0;
        PackedFlags.NX = Normal[1] || Sticky;
        PackedFlags.UF = Tiny && PackedFlags.NX;
        PackedResult = {Sign, Field[62:0]};
        if (E > 1023 || Field >= 64'h7FF0000000000000)
        begin
            PackedFlags.OF = 1'b1;
            PackedFlags.NX = 1'b1;
            PackedResult = {Sign, 63'h7FF0000000000000};
            if (Mode == RTZ || (Mode == RDN && !Sign) || (Mode == RUP && Sign))
                PackedResult = {Sign, 63'h7FEFFFFFFFFFFFFF};
        end
    end

    // Decodes the state into the handshake outputs.
    always_comb
    begin
        busy = state_reg inside {DIV_DIV, ROUND_DIV};
        done = state_reg == DONE_DIV;
    end

    // Sequences a request through the recurrence, rounding and response.
    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n)
        begin
            state_reg <= IDLE_DIV;
            result <= '0;
            flags <= '0;
            IsRoot <= 1'b0;
            Sign <= 1'b0;
            Mode <= RNE;
            Exponent <= '0;
            Divisor <= '0;
            Radicand <= '0;
            Remainder <= '0;
            Quotient <= '0;
            Count <= '0;
        end
        else
        begin
            // Selects the work of the current state.
            case (state_reg)
                IDLE_DIV: if (valid)
                begin
                    if (Special)
                    begin
                        result <= SpecialResult;
                        flags <= SpecialFlags;
                        state_reg <= DONE_DIV;
                    end
                    else
                    begin
                        IsRoot <= sqrt_i;
                        Mode <= rm;
                        Sign <= !sqrt_i && (a[63] ^ b[63]);
                        Divisor <= BValue.Mantissa;
                        Quotient <= '0;
                        Count <= 6'd54;
                        if (sqrt_i)
                        begin
                            Exponent <= $signed(AValue.Exponent) >>> 1;
                            Radicand <= {1'b0, AValue.Mantissa, 56'b0} << AValue.Exponent[0];
                            Remainder <= '0;
                        end
                        else
                        begin
                            Exponent <= AValue.Exponent - BValue.Exponent;
                            Remainder <= 58'(AValue.Mantissa);
                        end
                        state_reg <= DIV_DIV;
                    end
                end
                DIV_DIV:
                begin
                    Quotient <= {Quotient[53:0], !Difference[58]};
                    Remainder <= Residue;
                    Radicand <= Radicand << 2;
                    Count <= Count - 1'b1;
                    if (Count == 0)
                        state_reg <= ROUND_DIV;
                end
                ROUND_DIV:
                begin
                    result <= PackedResult;
                    flags <= PackedFlags;
                    state_reg <= DONE_DIV;
                end
                default: state_reg <= IDLE_DIV;
            endcase
        end
    end
endmodule : flp_divsqrt

import shared_pkg::*;

// Instantiated in risc_fpu as fma_unit.
module flp_fma
#(
    parameter flp_t PRECISION   = SINGLE,
    parameter int   STAGES      = 4,
    localparam int  WIDTH       = (PRECISION == SINGLE) ? 32 : 64
)(
    input  logic clk,
    input  logic rst,

    input  logic valid,
    input  logic [WIDTH-1:0] InA,
    input  logic [WIDTH-1:0] InB,
    input  logic [WIDTH-1:0] InC,
    input  logic NegProduct,
    input  logic NegAddend,
    input  logic NoAddend,
    input  logic Narrow,
    input  round_mode_t RoundMode,

    output logic busy,
    output logic done,
    output logic [WIDTH-1:0] Result,
    output fflags_t Fflags
);

    localparam int EXP_BITS   = (PRECISION == SINGLE) ? 8  : 11;
    localparam int FRAC_BITS  = (PRECISION == SINGLE) ? 23 : 52;
    localparam int BIAS       = (PRECISION == SINGLE) ? 127: 1023;
    localparam int MANT_BITS  = FRAC_BITS + 1;
    localparam int PROD_BITS  = 2 * MANT_BITS;
    localparam int PROD_LSB   = MANT_BITS + 2;
    localparam int SUM_BITS   = 3 * MANT_BITS + 3;
    localparam int TOP_BIAS   = SUM_BITS - 1 - (2 * FRAC_BITS) - PROD_LSB;
    localparam int EXP_MAX    = (2 ** EXP_BITS) - 1;

    typedef enum logic [2:0]
    {
        IDLE_FMA  = 3'b000,
        SPLIT_FMA = 3'b001,
        MUL_FMA   = 3'b010,
        ALIGN_FMA = 3'b011,
        NORM_FMA  = 3'b100,
        DONE_FMA  = 3'b101
    } fma_state_t;

    fma_state_t state_reg, state_next;
    logic [WIDTH-1:0] A_reg, A_next;
    logic [WIDTH-1:0] B_reg, B_next;
    logic [WIDTH-1:0] C_reg, C_next;
    logic NegProduct_reg, NegProduct_next;
    logic NegAddend_reg, NegAddend_next;
    logic NoAddend_reg, NoAddend_next;
    round_mode_t RoundMode_reg, RoundMode_next;
    logic [MANT_BITS-1:0] MantA_reg, MantA_next;
    logic [MANT_BITS-1:0] MantB_reg, MantB_next;
    logic [MANT_BITS-1:0] MantC_reg, MantC_next;
    int ProdExp_reg, ProdExp_next;
    int EffExpC_reg, EffExpC_next;
    logic SignP_reg, SignP_next;
    logic SignAdd_reg, SignAdd_next;
    logic Invalid_reg, Invalid_next;
    logic ResIsNan_reg, ResIsNan_next;
    logic ResIsInf_reg, ResIsInf_next;
    logic ResInfSign_reg, ResInfSign_next;
    logic BoothStart_reg, BoothStart_next;
    logic [SUM_BITS-1:0] SumMag_reg, SumMag_next;
    logic SignSum_reg, SignSum_next;
    int BaseExp_reg, BaseExp_next;
    logic [WIDTH-1:0] Result_reg, Result_next;
    fflags_t Fflags_reg, Fflags_next;

    // Registers the FSM state, operands, operation flags, rounding mode, unpacked mantissas and the intermediate sum fields.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            state_reg <= IDLE_FMA;
            A_reg <= '0;
            B_reg <= '0;
            C_reg <= '0;
            NegProduct_reg <= 1'b0;
            NegAddend_reg <= 1'b0;
            NoAddend_reg <= 1'b0;
            RoundMode_reg <= RNE;
            MantA_reg <= '0;
            MantB_reg <= '0;
            MantC_reg <= '0;
            ProdExp_reg <= 0;
            EffExpC_reg <= 0;
            SignP_reg <= 1'b0;
            SignAdd_reg <= 1'b0;
            Invalid_reg <= 1'b0;
            ResIsNan_reg <= 1'b0;
            ResIsInf_reg <= 1'b0;
            ResInfSign_reg <= 1'b0;
            BoothStart_reg <= 1'b0;
            SumMag_reg <= '0;
            SignSum_reg <= 1'b0;
            BaseExp_reg <= 0;
            Result_reg <= '0;
            Fflags_reg <= '0;
        end
        else
        begin
            state_reg <= state_next;
            A_reg <= A_next;
            B_reg <= B_next;
            C_reg <= C_next;
            NegProduct_reg <= NegProduct_next;
            NegAddend_reg <= NegAddend_next;
            NoAddend_reg <= NoAddend_next;
            RoundMode_reg <= RoundMode_next;
            MantA_reg <= MantA_next;
            MantB_reg <= MantB_next;
            MantC_reg <= MantC_next;
            ProdExp_reg <= ProdExp_next;
            EffExpC_reg <= EffExpC_next;
            SignP_reg <= SignP_next;
            SignAdd_reg <= SignAdd_next;
            Invalid_reg <= Invalid_next;
            ResIsNan_reg <= ResIsNan_next;
            ResIsInf_reg <= ResIsInf_next;
            ResInfSign_reg <= ResInfSign_next;
            BoothStart_reg <= BoothStart_next;
            SumMag_reg <= SumMag_next;
            SignSum_reg <= SignSum_next;
            BaseExp_reg <= BaseExp_next;
            Result_reg <= Result_next;
            Fflags_reg <= Fflags_next;
        end
    end

    // Shifts right by Amount and ORs every discarded bit into bit zero as a sticky jam.
    function automatic logic [SUM_BITS-1:0] ShiftJam
    (
        input logic [SUM_BITS-1:0] x,
        input int n
    );
        logic [SUM_BITS-1:0] lost_mask;
        logic [SUM_BITS-1:0] shifted;

        lost_mask = '0;
        shifted = '0;
        if (n >= SUM_BITS)
        begin
            shifted[0] = |x;
        end
        else
        begin
            lost_mask = ~({SUM_BITS{1'b1}} << n);
            shifted = x >> n;
            shifted[0] = shifted[0] | (|(x & lost_mask));
        end
        ShiftJam = shifted;
    endfunction: ShiftJam

    // Increment decision of a rounding mode for a magnitude with LSB lsb, round bit rb, sticky st.
    function automatic logic RoundUp
    (
        input logic lsb,
        input logic rb,
        input logic st,
        input logic negative,
        input round_mode_t mode
    );
        // Selects the round-up condition of the rounding mode from the round, sticky and sign bits.
        case (mode)
            RTZ:     RoundUp = 1'b0;
            RDN:     RoundUp = (rb | st) & negative;
            RUP:     RoundUp = (rb | st) & !negative;
            RMM:     RoundUp = rb;
            default: RoundUp = rb & (st | lsb);
        endcase
    endfunction: RoundUp

    logic SignA, SignB, SignC;
    logic [EXP_BITS-1:0] ExpA, ExpB, ExpC;
    logic [FRAC_BITS-1:0] FracA, FracB, FracC;
    logic AIsNan, BIsNan, CIsNan;
    logic AIsSnan, BIsSnan, CIsSnan;
    logic AIsInf, BIsInf, CIsInf;
    logic AIsZero, BIsZero;
    logic [MANT_BITS-1:0] MantA, MantB, MantC;
    int EffExpA, EffExpB, EffExpC;
    logic SignP, SignAdd;

    // Splits the operand registers into sign, exponent and fraction and zeroes the addend when there is none.
    always_comb
    begin: unpack
        SignA = A_reg[WIDTH-1];
        ExpA  = A_reg[WIDTH-2 -: EXP_BITS];
        FracA = A_reg[FRAC_BITS-1:0];
        SignB = B_reg[WIDTH-1];
        ExpB  = B_reg[WIDTH-2 -: EXP_BITS];
        FracB = B_reg[FRAC_BITS-1:0];
        SignC = C_reg[WIDTH-1];
        ExpC  = C_reg[WIDTH-2 -: EXP_BITS];
        FracC = C_reg[FRAC_BITS-1:0];
        if (NoAddend_reg)
        begin
            ExpC  = '0;
            FracC = '0;
        end

        AIsNan  = (ExpA == EXP_MAX[EXP_BITS-1:0]) && (FracA != '0);
        BIsNan  = (ExpB == EXP_MAX[EXP_BITS-1:0]) && (FracB != '0);
        CIsNan  = (ExpC == EXP_MAX[EXP_BITS-1:0]) && (FracC != '0);
        AIsSnan = AIsNan && !FracA[FRAC_BITS-1];
        BIsSnan = BIsNan && !FracB[FRAC_BITS-1];
        CIsSnan = CIsNan && !FracC[FRAC_BITS-1];
        AIsInf  = (ExpA == EXP_MAX[EXP_BITS-1:0]) && (FracA == '0);
        BIsInf  = (ExpB == EXP_MAX[EXP_BITS-1:0]) && (FracB == '0);
        CIsInf  = (ExpC == EXP_MAX[EXP_BITS-1:0]) && (FracC == '0);
        AIsZero = (ExpA == '0) && (FracA == '0);
        BIsZero = (ExpB == '0) && (FracB == '0);

        MantA = {(ExpA != '0), FracA};
        MantB = {(ExpB != '0), FracB};
        MantC = {(ExpC != '0), FracC};
        EffExpA = int'(ExpA);
        EffExpB = int'(ExpB);
        EffExpC = int'(ExpC);
        if (ExpA == '0)
        begin
            EffExpA = 1;
        end
        if (ExpB == '0)
        begin
            EffExpB = 1;
        end
        if (ExpC == '0)
        begin
            EffExpC = 1;
        end

        SignP = SignA ^ SignB ^ NegProduct_reg;
        SignAdd = SignC ^ NegAddend_reg;
        if (NoAddend_reg)
        begin
            SignAdd = SignP;
        end
    end: unpack

    logic InfTimesZero;
    logic ProdIsInf;
    logic InfMinusInf;
    logic Invalid;
    logic ResIsNan;
    logic ResIsInf;
    logic ResInfSign;

    // Detects NaN, infinity and invalid-operation results of the fused operation.
    always_comb
    begin: special
        InfTimesZero = (AIsInf && BIsZero) || (AIsZero && BIsInf);
        ProdIsInf    = (AIsInf || BIsInf) && !InfTimesZero && !AIsNan && !BIsNan;
        InfMinusInf  = ProdIsInf && CIsInf && (SignP != SignAdd);
        Invalid      = AIsSnan || BIsSnan || CIsSnan || InfTimesZero || InfMinusInf;
        ResIsNan     = AIsNan || BIsNan || CIsNan || InfTimesZero || InfMinusInf;
        ResIsInf     = !ResIsNan && (ProdIsInf || CIsInf);
        ResInfSign   = SignAdd;
        if (ProdIsInf)
        begin
            ResInfSign = SignP;
        end
    end: special

    logic BoothDone;
    logic [PROD_BITS-1:0] Product;
    logic [SUM_BITS-1:0] ProdWin, AddWin;
    logic [SUM_BITS-1:0] SumMag;
    logic SignSum;
    logic SubOp, Neg;
    logic [SUM_BITS:0] SumExt;
    logic ProdIsZero;
    int ProdExp;
    int BaseExp;
    int AlignShift;

    booth_multiplier_seq #(.FRAC_BITS(FRAC_BITS), .STAGES(STAGES)) MantMul
    (
        .clk(clk),
        .rst(rst),
        .start(BoothStart_reg),
        .mant_a(MantA_reg),
        .mant_b(MantB_reg),
        .done(BoothDone),
        .product(Product)
    );

    // Computes the product exponent, with the minimum exponent for a zero product.
    always_comb
    begin: product_exp
        ProdIsZero = AIsZero || BIsZero;
        ProdExp = EffExpA + EffExpB - BIAS;
        if (ProdIsZero)
        begin
            ProdExp = 1 - BIAS;
        end
    end: product_exp

    // Aligns the product and the addend by the exponent difference with sticky jam, then adds or subtracts them.
    always_comb
    begin: align
        AlignShift = EffExpC_reg - ProdExp_reg + FRAC_BITS;
        ProdWin = SUM_BITS'(Product) << PROD_LSB;
        AddWin  = SUM_BITS'(MantC_reg) << (PROD_LSB + MANT_BITS);
        BaseExp = ProdExp_reg;
        if (AlignShift > MANT_BITS)
        begin
            ProdWin = ShiftJam(ProdWin, AlignShift - MANT_BITS);
            BaseExp = EffExpC_reg - 1;
        end
        else
        begin
            AddWin = ShiftJam(AddWin, MANT_BITS - AlignShift);
        end

        SubOp = (SignP_reg != SignAdd_reg);
        SumExt = {1'b0, ProdWin} + {1'b0, AddWin ^ {SUM_BITS{SubOp}}} + (SUM_BITS+1)'(SubOp);
        Neg = 1'b0;
        if (SubOp)
        begin
            Neg = ~SumExt[SUM_BITS];
        end

        SumMag = SumExt[SUM_BITS-1:0];
        SignSum = SignP_reg;
        if (Neg)
        begin
            SumMag = -SumExt[SUM_BITS-1:0];
            SignSum = SignAdd_reg;
        end
    end: align

    logic [$clog2(SUM_BITS)-1:0] Lz;
    logic SumIsZero;

    lzc_wr #(.WIDTH(SUM_BITS)) SumLzc
    (
        .A_in(SumMag_reg),
        .leading_zeros(Lz),
        .is_zero(SumIsZero)
    );

    logic [SUM_BITS-1:0] Norm;
    int ExpTop;
    int NormShift;
    int ExpNorm;

    // Normalises the sum by its leading-zero count, limited by the exponent so that subnormals stay denormalised.
    always_comb
    begin: normalize
        ExpTop = BaseExp_reg + TOP_BIAS;
        NormShift = int'(Lz);
        if (NormShift > ExpTop - 1)
        begin
            NormShift = ExpTop - 1;
        end
        ExpNorm = ExpTop - NormShift;
        if (NormShift >= 0)
        begin
            Norm = SumMag_reg << NormShift;
        end
        else
        begin
            Norm = ShiftJam(SumMag_reg, -NormShift);
        end
    end: normalize

    logic [MANT_BITS-1:0] Mant;
    logic RoundBit, Sticky;
    logic [MANT_BITS-1:0] MantAlt;
    logic RoundBitAlt, StickyAlt;
    logic Up, UpAlt, Tiny, Inexact;
    logic ToInf;
    logic ZeroSign;
    logic [MANT_BITS:0] Quot;
    int ExpOut;
    logic [WIDTH-1:0] ResultCalc;
    fflags_t FflagsCalc;

    // Rounds the normalised sum and detects inexact, underflow and overflow.
    always_comb
    begin: round_pack
        Mant        = Norm[SUM_BITS-1 -: MANT_BITS];
        RoundBit    = Norm[SUM_BITS-1-MANT_BITS];
        Sticky      = |Norm[SUM_BITS-2-MANT_BITS:0];
        MantAlt     = Norm[SUM_BITS-2 -: MANT_BITS];
        RoundBitAlt = Norm[SUM_BITS-2-MANT_BITS];
        StickyAlt   = |Norm[SUM_BITS-3-MANT_BITS:0];

        Up      = !Narrow && RoundUp(Mant[0], RoundBit, Sticky, SignSum_reg, RoundMode_reg);
        UpAlt   = RoundUp(MantAlt[0], RoundBitAlt, StickyAlt, SignSum_reg, RoundMode_reg);
        Inexact = RoundBit | Sticky;
        Tiny    = !Norm[SUM_BITS-1] && !((&MantAlt) && UpAlt);

        Quot   = {1'b0, Mant} + (MANT_BITS+1)'(Up);
        ExpOut = ExpNorm;
        if (Quot[MANT_BITS])
        begin
            Quot = Quot >> 1;
            ExpOut = ExpNorm + 1;
        end

        // Selects overflow to infinity or to the largest finite value for the rounding mode.
        case (RoundMode_reg)
            RTZ:     ToInf = 1'b0;
            RDN:     ToInf = SignSum_reg;
            RUP:     ToInf = !SignSum_reg;
            default: ToInf = 1'b1;
        endcase

        ZeroSign = SignP_reg;
        if (SignP_reg != SignAdd_reg)
        begin
            ZeroSign = (RoundMode_reg == RDN);
        end

        ResultCalc = {SignSum_reg, ExpOut[EXP_BITS-1:0], Quot[FRAC_BITS-1:0]};
        FflagsCalc = '0;
        FflagsCalc.NX = Inexact;
        FflagsCalc.UF = Tiny && Inexact;
        if (!Quot[FRAC_BITS])
        begin
            ResultCalc = {SignSum_reg, {EXP_BITS{1'b0}}, Quot[FRAC_BITS-1:0]};
        end
        else if (ExpOut >= EXP_MAX)
        begin
            FflagsCalc.NX = 1'b1;
            FflagsCalc.OF = 1'b1;
            if (ToInf)
            begin
                ResultCalc = {SignSum_reg, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
            end
            else
            begin
                ResultCalc = {SignSum_reg, {(EXP_BITS-1){1'b1}}, 1'b0, {FRAC_BITS{1'b1}}};
            end
        end

        if (ResIsNan_reg)
        begin
            ResultCalc = {1'b0, {EXP_BITS{1'b1}}, 1'b1, {(FRAC_BITS-1){1'b0}}};
            FflagsCalc = '0;
            FflagsCalc.NV = Invalid_reg;
        end
        else if (ResIsInf_reg)
        begin
            ResultCalc = {ResInfSign_reg, {EXP_BITS{1'b1}}, {FRAC_BITS{1'b0}}};
            FflagsCalc = '0;
        end
        else if (SumIsZero)
        begin
            ResultCalc = {ZeroSign, {(WIDTH-1){1'b0}}};
            FflagsCalc = '0;
        end
    end: round_pack

    // Computes the next FSM state and register inputs of the fused multiply-add sequence.
    always_comb
    begin: control
        state_next = state_reg;
        A_next = A_reg;
        B_next = B_reg;
        C_next = C_reg;
        NegProduct_next = NegProduct_reg;
        NegAddend_next = NegAddend_reg;
        NoAddend_next = NoAddend_reg;
        RoundMode_next = RoundMode_reg;
        MantA_next = MantA_reg;
        MantB_next = MantB_reg;
        MantC_next = MantC_reg;
        ProdExp_next = ProdExp_reg;
        EffExpC_next = EffExpC_reg;
        SignP_next = SignP_reg;
        SignAdd_next = SignAdd_reg;
        Invalid_next = Invalid_reg;
        ResIsNan_next = ResIsNan_reg;
        ResIsInf_next = ResIsInf_reg;
        ResInfSign_next = ResInfSign_reg;
        BoothStart_next = 1'b0;
        SumMag_next = SumMag_reg;
        SignSum_next = SignSum_reg;
        BaseExp_next = BaseExp_reg;
        Result_next = Result_reg;
        Fflags_next = Fflags_reg;

        busy = (state_reg != IDLE_FMA) && (state_reg != DONE_FMA);
        done = (state_reg == DONE_FMA);
        Result = Result_reg;
        Fflags = Fflags_reg;

        // Steps the FSM through idle, split, multiply, align, normalise and done.
        case (state_reg)
            IDLE_FMA:
            begin
                if (valid)
                begin
                    A_next = InA;
                    B_next = InB;
                    C_next = InC;
                    NegProduct_next = NegProduct;
                    NegAddend_next = NegAddend;
                    NoAddend_next = NoAddend;
                    RoundMode_next = RoundMode;
                    state_next = SPLIT_FMA;
                end
            end

            SPLIT_FMA:
            begin
                MantA_next = MantA;
                MantB_next = MantB;
                MantC_next = MantC;
                ProdExp_next = ProdExp;
                EffExpC_next = EffExpC;
                SignP_next = SignP;
                SignAdd_next = SignAdd;
                Invalid_next = Invalid;
                ResIsNan_next = ResIsNan;
                ResIsInf_next = ResIsInf;
                ResInfSign_next = ResInfSign;
                BoothStart_next = 1'b1;
                state_next = MUL_FMA;
            end

            MUL_FMA:
            begin
                if (BoothDone)
                begin
                    state_next = ALIGN_FMA;
                end
            end

            ALIGN_FMA:
            begin
                SumMag_next = SumMag;
                SignSum_next = SignSum;
                BaseExp_next = BaseExp;
                state_next = NORM_FMA;
            end

            NORM_FMA:
            begin
                Result_next = ResultCalc;
                Fflags_next = FflagsCalc;
                state_next = DONE_FMA;
            end

            DONE_FMA:
            begin
                state_next = IDLE_FMA;
            end

            default:
            begin
                state_next = IDLE_FMA;
            end
        endcase
    end: control

endmodule: flp_fma

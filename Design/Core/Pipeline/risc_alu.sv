import shared_pkg::*;

// Instantiated in execute_stage as ALU.
module risc_alu 
#(
    parameter int DATA_WIDTH = 32
) 
(
    input signed [DATA_WIDTH-1:0] SrcA,
    input signed [DATA_WIDTH-1:0] SrcB,

    input alu_operation_t alu_control,
    input branch_t alu_branch_control,

    output logic branch_true,
    output logic signed [DATA_WIDTH:0] Y
);

    localparam int LOG_WIDTH = $clog2(DATA_WIDTH);

    logic signed [2*DATA_WIDTH - 1:0] MulOutput;
    mul_sel_t mul_sel;
    logic [LOG_WIDTH-1:0] Shamt;

    logic ExtendSign;
    logic [DATA_WIDTH:0] AdderA;
    logic [DATA_WIDTH:0] AdderB;
    logic AdderCarryIn;
    logic [DATA_WIDTH:0] AdderResult;
    logic LessThan;

    logic [DATA_WIDTH-1:0] SrcAReversed;
    logic [DATA_WIDTH:0] ShiftOperand;
    logic [DATA_WIDTH:0] ShiftFill;
    logic [DATA_WIDTH:0] ShiftResult;
    logic [DATA_WIDTH:0] ShiftResultReversed;

    // Takes the shift amount from the low bits of the second operand.
    always_comb
    begin
        Shamt = SrcB[LOG_WIDTH-1:0];
    end

    // Selects the signedness of the multiplier operands for MUL, MULH, MULHU and MULHSU.
    always_comb 
    begin
        if((alu_control == MUL) || (alu_control == MULH))
            mul_sel = sign;
        else if((alu_control == MULHU))
            mul_sel = unsign;
        else if((alu_control == MULHSU))
            mul_sel = signXunsign;
        else
            mul_sel = error;
    end

    wallace_tree #(.WIDTH(DATA_WIDTH)) mul (
        .A(SrcA),
        .B(SrcB),
        .sel(mul_sel),
        .P(MulOutput)
    );

    // Computes the shared add, subtract and compare result with the sign extension chosen by the operation.
    always_comb
    begin
        ExtendSign = 1'b1;
        if(alu_control == SLTU)
            ExtendSign = 1'b0;
        AdderA = {ExtendSign & SrcA[DATA_WIDTH-1], SrcA};
        AdderB = {ExtendSign & SrcB[DATA_WIDTH-1], SrcB};
        AdderCarryIn = 1'b0;
        if(alu_control inside {SUB, SLT, SLTU})
        begin
            AdderB = ~AdderB;
            AdderCarryIn = 1'b1;
        end
        AdderResult = AdderA + AdderB + (DATA_WIDTH+1)'(AdderCarryIn);
        LessThan = AdderResult[DATA_WIDTH];
    end

    // Reverses the first operand bits so that one right shifter also performs left shifts.
    always_comb
    begin
        SrcAReversed = '0;
        for (int Bit = 0; Bit < DATA_WIDTH; Bit++)
        begin
            SrcAReversed[Bit] = SrcA[DATA_WIDTH-1-Bit];
        end
    end

    // Extends and fills the shift operand for arithmetic and logical shifts and shifts it right by the shift amount.
    always_comb
    begin
        ShiftOperand = {1'b0, SrcA};
        ShiftFill = '0;
        if(alu_control == SRA)
        begin
            ShiftOperand = {SrcA[DATA_WIDTH-1], SrcA};
            ShiftFill = {(DATA_WIDTH+1){SrcA[DATA_WIDTH-1]}};
        end
        else if(alu_control == SLL)
        begin
            ShiftOperand = {SrcAReversed, 1'b0};
        end
        ShiftResult = (DATA_WIDTH+1)'({ShiftFill, ShiftOperand} >> Shamt);
    end

    // Reverses the shifter result bits to give the left-shift result.
    always_comb
    begin
        ShiftResultReversed = '0;
        for (int Bit = 0; Bit < (DATA_WIDTH+1); Bit++)
        begin
            ShiftResultReversed[Bit] = ShiftResult[DATA_WIDTH-Bit];
        end
    end

    // Selects the ALU result from the operation.
    always_comb 
    begin
        Y = '0;
        // Selects the arithmetic, logic, shift, compare, multiply or divide result by alu_control.
        case(alu_control)
            ADD     :   Y = $signed(AdderResult);
            SUB     :   Y = $signed(AdderResult);
            AND     :   Y = SrcA & SrcB;
            OR      :   Y = SrcA | SrcB;
            XOR     :   Y = SrcA ^ SrcB;
            SLT     :   Y[0] = LessThan;
            SLTU    :   Y[0] = LessThan;
            SLL     :   Y = ShiftResultReversed;
            SRL     :   Y = ShiftResult;
            SRA     :   Y = ShiftResult;
            MUL     :   Y = MulOutput[DATA_WIDTH-1:0];
            MULH    :   Y = MulOutput[2*DATA_WIDTH-1:DATA_WIDTH];
            MULHSU  :   Y = MulOutput[2*DATA_WIDTH-1:DATA_WIDTH];
            MULHU   :   Y = $unsigned(MulOutput[2*DATA_WIDTH-1:DATA_WIDTH]);
            default :   Y = '0;
        endcase 
    end

    // Evaluates the branch condition from the subtraction result.
    always_comb 
    begin
        branch_true = 1'b0;
        // Selects the branch condition from the compare result by branch type.
        case(alu_branch_control)
            BEQ     :   branch_true = ~|Y;
            BNE     :   branch_true = |Y;
            BLT     :   branch_true = Y[DATA_WIDTH];
            BGE     :   branch_true = ~Y[DATA_WIDTH];
            BLTU    :   branch_true = Y[0];
            BGEU    :   branch_true = ~Y[0];
            default :   branch_true = 1'b0;
        endcase
    end

endmodule

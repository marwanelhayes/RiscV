import shared_pkg::*;

// Instantiated in memory_stage as AmoUnit.
module amo_unit
#(
    parameter int DATA_WIDTH = 32
)
(
    input  amo_op_t               AmoOp,
    input  logic                  IsWord,

    input  logic [DATA_WIDTH-1:0] OldData,
    input  logic [DATA_WIDTH-1:0] SrcData,

    output logic [DATA_WIDTH-1:0] NewData
);

    logic [DATA_WIDTH-1:0] A, B;
    logic                  SignedCmp;
    logic [DATA_WIDTH:0]   ExtA, ExtB;
    logic [DATA_WIDTH:0]   Diff;
    logic                  Less;

    // Computes the signed or unsigned comparison of the old memory word and the source operand.
    always_comb
    begin
        A = OldData;
        B = SrcData;
        NewData = B;
        if(IsWord)
            B = DATA_WIDTH'(signed'(SrcData[31:0]));
        SignedCmp = (AmoOp == AMO_MIN) || (AmoOp == AMO_MAX);
        ExtA = {1'b0, A};
        ExtB = {1'b0, B};
        if (SignedCmp)
        begin
            ExtA = {A[DATA_WIDTH-1], A};
            ExtB = {B[DATA_WIDTH-1], B};
        end
        Diff = ExtA - ExtB;
        Less = Diff[DATA_WIDTH];
        // Selects the AMO result: arithmetic, logical, min/max by comparison, or the source for AMOSWAP.
        case(AmoOp)
            AMO_ADD:  NewData = A + B;
            AMO_XOR:  NewData = A ^ B;
            AMO_AND:  NewData = A & B;
            AMO_OR:   NewData = A | B;
            AMO_MIN, AMO_MINU:
            begin
                if (Less)
                    NewData = A;
                else
                    NewData = B;
            end
            AMO_MAX, AMO_MAXU:
            begin
                if (Less)
                    NewData = B;
                else
                    NewData = A;
            end
            default:  NewData = B;
        endcase
    end

endmodule

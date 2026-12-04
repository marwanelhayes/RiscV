// =============================================================================
// risc_alu.sv
// -----------------------------------------------------------------------------
// Arithmetic Logic Unit for RISC-V processor.
//
// Responsibilities:
//   - Perform arithmetic operations (ADD, SUB)
//   - Perform logical operations (AND, OR, XOR)
//   - Perform shift operations (SLL, SRL, SRA)
//   - Perform comparison operations (SLT, SLTU)
//   - Perform multiplication (MUL, MULH, MULHSU, MULHU)
//   - Evaluate branch conditions
//
// Division (DIV, DIVU, REM, REMU) is multi-cycle: the divider sits in the
// execute stage, which selects its result.
//
// Instantiates:
//   - wallace_tree: fast multiplication tree
// =============================================================================
import shared_pkg::*;

module risc_alu 
#(
    parameter int DATA_WIDTH = 32
) 
(
    // ─── Operand inputs ───────────────────────────────────────────────────────
    input  signed          [DATA_WIDTH-1:0] SrcA,               // First operand
    input  signed          [DATA_WIDTH-1:0] SrcB,               // Second operand

    // ─── Operation select ─────────────────────────────────────────────────────
    input  alu_operation_t                  alu_control,        // ALU operation type
    input  branch_t                         alu_branch_control, // Branch comparison type

    // ─── Outputs ─────────────────────────────────────────────────────────────
    output logic                            branch_true,        // Branch condition met
    output logic signed    [DATA_WIDTH:0]   Y                   // Result (extra bit for overflow)
);

    localparam int LOG_WIDTH = $clog2(DATA_WIDTH);

    // ─── Internal wires – arithmetic units ───────────────────────────────────
    logic signed [2*DATA_WIDTH - 1:0] MulOutput;   // Multiplication result
    mul_sel_t mul_sel;                             // Multiplication select
    logic [LOG_WIDTH-1:0] Shamt;                   // Shift amount (Unprivileged §2.4)

    always_comb
    begin
        Shamt = SrcB[LOG_WIDTH-1:0];
    end

    // ─── Multiplication operand selection ───────────────────────────────────
    always_comb 
    begin
        if((alu_control == MUL) || (alu_control == MULH))
            mul_sel = sign;                        // Signed × Signed
        else if((alu_control == MULHU))
            mul_sel = unsign;                      // Unsigned × Unsigned
        else if((alu_control == MULHSU))
            mul_sel = signXunsign;                 // Signed × Unsigned
        else
            mul_sel = error;
    end

    // ─── risc_alu: multiplication unit ───────────────────────────────────────
    wallace_tree #(.WIDTH(DATA_WIDTH)) mul (
        .A(SrcA),
        .B(SrcB),
        .sel(mul_sel),
        .P(MulOutput)
    );

    // ─── ALU operation execution ────────────────────────────────────────────
    always_comb 
    begin
        Y = '0;
        case(alu_control)
            // ── Arithmetic ───────────────────────────────────────────────────
            ADD     :   Y = $signed(SrcA) + $signed(SrcB); 
            SUB     :   Y = $signed(SrcA) - $signed(SrcB);
            // ── Logical ─────────────────────────────────────────────────────
            AND     :   Y = SrcA & SrcB;
            OR      :   Y = SrcA | SrcB;
            XOR     :   Y = SrcA ^ SrcB;
            // ── Compare ─────────────────────────────────────────────────────
            SLT     :   begin
                            if($signed(SrcA) < $signed(SrcB))
                                Y[0] = 1'b1;
                            else
                                Y[0] = 1'b0;
                        end
            SLTU    :   begin
                            if($unsigned(SrcA) < $unsigned(SrcB))
                                Y[0] = 1'b1;
                            else
                                Y[0] = 1'b0;
                        end
            // ── Shift ────────────────────────────────────────────────────────
            SLL     :   Y = $unsigned(SrcA) << $unsigned(Shamt);
            SRL     :   Y = $unsigned(SrcA) >> $unsigned(Shamt);
            SRA     :   Y = $signed(SrcA) >>> $unsigned(Shamt);
            // ── Multiply ─────────────────────────────────────────────────────
            MUL     :   Y = MulOutput[DATA_WIDTH-1:0];
            MULH    :   Y = MulOutput[2*DATA_WIDTH-1:DATA_WIDTH];
            MULHSU  :   Y = MulOutput[2*DATA_WIDTH-1:DATA_WIDTH];
            MULHU   :   Y = $unsigned(MulOutput[2*DATA_WIDTH-1:DATA_WIDTH]);
        endcase 
    end

    // ─── Branch condition evaluation ────────────────────────────────────────
    always_comb 
    begin
        branch_true = 1'b0;
        case(alu_branch_control)
            // ── Equality branches ───────────────────────────────────────────
            BEQ     :   branch_true = ~|Y;         // Equal: result is zero
            BNE     :   branch_true = |Y;          // Not equal: result is non-zero
            // ── Signed comparison ───────────────────────────────────────────
            BLT     :   branch_true = Y[DATA_WIDTH];   // Less than (signed)
            BGE     :   branch_true = ~Y[DATA_WIDTH];  // Greater or equal (signed)
            // ── Unsigned comparison ─────────────────────────────────────────
            BLTU    :   branch_true = Y[0];             // Less than (unsigned)
            BGEU    :   branch_true = ~Y[0];            // Greater or equal (unsigned)
        endcase
    end

endmodule

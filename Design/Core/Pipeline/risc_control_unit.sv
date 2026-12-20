import shared_pkg::*;   

// Instantiated in decode_stage as CU.
module risc_control_unit 
#(
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int DATA_WIDTH = 32
)
(
    input opcode_t opcode,
    input [2:0] funct3,
    input [6:0] funct7,
    input csr_t CsrOperationD,
    input gpr_t Rs2,
    input [2:0] Frm,

    output alu_operation_t ALUControlD,
    output logic RegWriteD,
    output selector_t SelectorD,
    output logic MemWriteD,
    output logic MemReadD,
    output logic BranchD,
    output logic ImmediateD,
    output logic UpperD,
    output logic AuipcD,
    output logic ALUSrcD,
    output logic StoreD,
    output logic CsrAccessD,
    output logic MModeD,
    output logic JumpD,
    output logic JalrD,
    output logic WordOpD,
    output logic AmoD,
    output logic FenceID,
    output logic IllegaleInstructionD,

    output fpu_operation_t FPUControlD,
    output flp_t FmtD,
    output move_operation_t MoveOperationD,
    output logic FPURegWriteD,
    output logic FPUValidD,
    output logic FpLoadD,
    output logic FpStoreD
);

    logic [ALU_SUB_CONTROL_WIDTH-1:0] ALUControl;
    logic WriteFromFPU, RegWrite;
    logic FPUD;
    logic OpcodeIllegal;
    logic ALUIllegal;
    logic UsesALUDecoder;

    // Combines the integer and FPU write enables into one register write enable.
    always_comb
    begin
        RegWriteD = RegWrite | WriteFromFPU;
    end

    // Flags an illegal instruction from the opcode, ALU and FPU decoders.
    always_comb
    begin
        UsesALUDecoder = (opcode == R_TYPE) || (opcode == I_TYPE) ||
                         (opcode == OP_32)  || (opcode == OP_IMM_32);
        IllegaleInstructionD = OpcodeIllegal || (UsesALUDecoder && ALUIllegal) ||
                               (FPUD && !FPUValidD);
    end

    amo_op_t Funct5;

    // Takes the AMO operation from funct7 bits [6:2].
    always_comb
    begin
        Funct5 = amo_op_t'(funct7[6:2]);
    end

    opcode_decoder #(.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.DATA_WIDTH(DATA_WIDTH)) opdec(
        .opcode(opcode),
        .funct3(funct3),
        .funct5(Funct5),
        .Rs2(Rs2),
        .ALUControl(ALUControl),
        .Jump(JumpD),
        .Jalr(JalrD),
        .Branch(BranchD),
        .Immediate(ImmediateD),
        .Upper(UpperD),
        .Auipc(AuipcD),
        .CsrOperation(CsrOperationD),
        .MemWrite(MemWriteD),
        .MemRead(MemReadD),
        .Selector(SelectorD),
        .ALUSrc(ALUSrcD),
        .Store(StoreD),
        .RegWrite(RegWrite),
        .WordOp(WordOpD),
        .Amo(AmoD),
        .FenceI(FenceID),
        .CsrAccess(CsrAccessD),
        .MMode(MModeD),
        .FPU(FPUD),
        .FpLoad(FpLoadD),
        .FpStore(FpStoreD),
        .IllegaleInstruction(OpcodeIllegal)
    );
    

    alu_decoder #(.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.DATA_WIDTH(DATA_WIDTH)) aludec(
        .funct3(funct3),
        .funct7(funct7),
        .ALUControl(ALUControl),
        .WordOp(WordOpD),
        .ALUControlD(ALUControlD),
        .Illegal(ALUIllegal)
    );

    fpu_decoder #(.DATA_WIDTH(DATA_WIDTH)) fpudec(
        .funct3(funct3),
        .funct7(funct7),
        .Rs2(Rs2),
        .Opcode(opcode),
        .Frm(Frm),
        .FPUControlD(FPUControlD),
        .FmtD(FmtD),
        .MoveOperationD(MoveOperationD),
        .FPURegWriteD(FPURegWriteD),
        .Write(WriteFromFPU),
        .FPUValidD(FPUValidD)
    );


endmodule

// =============================================================================
// decode_stage.sv
// -----------------------------------------------------------------------------
// Instruction Decode stage of the RISC-V 5-stage pipeline.
//
// Responsibilities:
//   - Decode instruction fields (opcode, funct3, funct7, registers, immediates)
//   - Generate control signals for execution stage
//   - Read from integer and floating-point register files
//   - Compute PC-relative targets (branches, JAL, AUIPC) at XLEN width
//   - Handle special instructions: CSR, ECALL, EBREAK, MRET, WFI
//   - Flag illegal encodings (opcode, funct3/funct7, SYSTEM, read-only CSR writes)
//
// Instantiates:
//   - risc_control_unit: generates control signals based on instruction
//   - risc_reg_file: integer register file
//   - fp_reg_file: floating-point register file
// =============================================================================
import shared_pkg::*;

module decode_stage
#(
    parameter int DATA_WIDTH = 32,                  // XLEN
    parameter int ADDR_WIDTH = 32,                  // Physical address width (unused here)
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int FLP_WIDTH = 32,                   // FLEN
    parameter int INSTR_W = 32,                 // Instructions are 32-bit at any XLEN
    parameter int REG_ADDR_W = 5                // Register index width (32 integer / 32 FP registers)
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ── ID/EX register inputs ─────────────────────────────────────────────────
    input [DATA_WIDTH-1:0] PCPlus4D,        // Next sequential PC from fetch stage
    input IsCompressedD,                    // The instruction is 16 bits long
    input FetchExcHiD,                      // Its fetch fault hit the second parcel
    input [INSTR_W-1:0] InstructionD,   // Fetched instruction
    input ValidD,                           // IF/ID holds a real instruction
    input FetchExcD,                        // IF/ID holds a fetch access fault
    input exc_cause_t FetchExcCauseD,       // Cause of that fault

    // ── Write-back data from WB stage ────────────────────────────────────────
    input gpr_t RdW,                        // Destination register (GPR)
    input RegWriteW,                        // GPR write enable
    input signed [DATA_WIDTH-1:0] ResultW, // GPR write-back data
    input fpr_t RdFW,                       // Destination register (FPR)
    input [FLP_WIDTH-1:0] FPUOutW,         // FPR write-back data
    input FPURegWriteW,                     // FPR write enable
    input [2:0] Frm,                        // Dynamic rounding mode (fcsr.frm)
    input FsOff,                            // mstatus.FS = Off

    // ── Pipeline control ─────────────────────────────────────────────────────
    input FlushE,                           // Load a bubble into ID/EX
    input StallE,                           // Hold ID/EX

    // ── GPR outputs to execute stage ─────────────────────────────────────────
    output gpr_t Rs1E,                      // Source register 1 index
    output gpr_t Rs2E,                      // Source register 2 index
    output gpr_t Rs1D,                      // Current instruction rs1 (x0 if unused)
    output gpr_t Rs2D,                      // Current instruction rs2 (x0 if unused)
    output gpr_t RdE,                       // Destination register index
    output logic signed [DATA_WIDTH-1:0] RD1E,  // GPR rs1 value
    output logic signed [DATA_WIDTH-1:0] RD2E,  // GPR rs2 value

    // ── Control signals to execute stage ────────────────────────────────────
    output logic ValidE,                    // ID/EX holds a real instruction
    output logic FetchExcE,                 // ID/EX holds a fetch access fault
    output exc_cause_t FetchExcCauseE,      // Cause of that fault
    output logic FetchExcHiE,               // ... on the second parcel (tval = PC + 2)
    output logic IsCompressedE,             // ID/EX instruction is 16 bits long
    output logic JumpE,                     // Jump instruction flag
    output logic JalrE,                     // Jump target from rs1 (JALR)
    output alu_operation_t ALUControlE,     // ALU operation select
    output logic signed [DATA_WIDTH-1:0] SignImmE,  // Sign-extended immediate
    output logic [DATA_WIDTH-1:0] PCBranchE,        // PC + immediate (branch/JAL target, AUIPC)
    output logic RegWriteE,                 // Register write enable
    output selector_t SelectorE,             // Write-back data select
    output logic MemWriteE,                 // Memory write enable
    output logic MemReadE,                  // Memory read enable
    output logic BranchE,                   // Branch instruction flag
    output logic ALUSrcE,                   // ALU second operand select
    output logic AuipcE,                    // ALU first operand is the PC
    output logic WordOpE,                   // RV64 32-bit operation
    output logic AmoE,                      // A extension instruction
    output amo_op_t AmoOpE,                 // A extension operation (funct5)

    // ── CSR interface ─────────────────────────────────────────────────────────
    output csr_t CsrOperationE,             // CSR operation type
    output csr_index_t CsrIndexE,          // CSR register address
    output logic CsrAccessE,               // CSR access enable

    // ── Special instruction flags ────────────────────────────────────────────
    output logic EcallE,                    // ECALL instruction flag
    output logic EbreakE,                   // EBREAK instruction flag
    output logic MRetE,                     // MRET instruction flag
    output logic SRetE,                     // SRET instruction flag
    output logic FenceIE,                   // Instruction-fetch fence
    output logic WfiE,                      // WFI instruction flag
    output logic SFenceVmaE,                // SFENCE.VMA instruction flag
    output logic IllegaleInstructionE,      // Illegal instruction flag

    // ── Function field passthrough ───────────────────────────────────────────
    output logic [2:0] funct3E,             // funct3 field
    output logic [DATA_WIDTH-1:0] PCPlus4E,   // PC+4 to next stage

    // ── FPR outputs to execute stage ─────────────────────────────────────────
    output fpr_t RdFE,                      // FPR destination index
    output logic [FLP_WIDTH-1:0] RD1FE,   // FPR rs1 value
    output logic [FLP_WIDTH-1:0] RD2FE,   // FPR rs2 value
    output fpu_operation_t FPUControlE,   // FPU operation type
    output round_mode_t RoundModeE,        // Floating-point rounding mode
    output logic FPURegWriteE,             // FPR write enable
    output move_operation_t MoveOperationE,  // FPU move operation type
    output fpr_t Rs1FE,                    // FPR source register 1 index
    output fpr_t Rs2FE,                    // FPR source register 2 index
    output logic FPUValidE,                // Valid FPU operation flag
    output fpr_t Rs1FD,                    // Current instruction FPR rs1
    output fpr_t Rs2FD,                    // Current instruction FPR rs2
    output fpr_t Rs3FD,                    // Current instruction FPR rs3 (fused multiply-add)
    output fpr_t Rs3FE,                    // FPR source register 3 index
    output logic [FLP_WIDTH-1:0] RD3FE,    // FPR rs3 value
    output logic FpReadsD,                 // Current instruction reads an FPR
    output logic FpLoadE,                  // FLW
    output logic FpStoreE                  // FSW
);

    // ─── Internal wires and registers – ID stage ─────────────────────────────
    // GPR read data (combinational)
    logic signed [DATA_WIDTH-1:0] RD1D;
    logic signed [DATA_WIDTH-1:0] RD2D;

    // FPR read data (combinational)
    logic [FLP_WIDTH-1:0] RD1FD;
    logic [FLP_WIDTH-1:0] RD2FD;
    logic [FLP_WIDTH-1:0] RD3FD;

    // Immediate and branch computation
    logic signed [DATA_WIDTH-1:0] SignImmD;        // Sign-extended immediate
    logic [DATA_WIDTH-1:0] PCD;                    // PC of the decoded instruction
    logic [DATA_WIDTH-1:0] PCBranchD;             // PC + immediate

    // Control signals from control unit
    logic RegWriteD;
    selector_t SelectorD;
    logic MemWriteD;
    logic MemReadD;
    logic BranchD;
    logic ImmediateD;
    logic UpperD;
    logic AuipcD;
    logic ALUSrcD;
    logic StoreD;
    logic WordOpD;
    logic AmoD;
    amo_op_t AmoOpD;
    logic [2:0] funct3D;
    logic [6:0] funct7D;
    gpr_t RdD;
    fpr_t RdFD;
    alu_operation_t ALUControlD;
    fpu_operation_t FPUControlD;
    opcode_t opcodeD;
    logic JumpD;
    logic JalrD;
    csr_t CsrOperationD;
    logic CsrAccessD;
    csr_index_t CsrIndexD;
    logic MModeD;
    logic EcallD;
    logic EbreakD;
    logic MRetD;
    logic SRetD;
    logic WfiD;
    logic SFenceVmaD;
    logic FenceID;
    logic SystemIllegalD;                  // Unknown SYSTEM (funct3 = 000) encoding
    logic IllegaleInstructionD;
    logic CsrReadOnlyWriteD;               // CSR write to the read-only address space
    round_mode_t RoundModeD;
    move_operation_t MoveOperationD;
    logic FPURegWriteD;
    logic FPURegWriteCU;                   // FPR write from the FPU decoder
    logic FPUValidD;
    logic FpLoadD;
    logic FpStoreD;
    logic FPUD;                            // OP-FP or fused multiply-add
    logic FpInsnD;                         // Every F opcode

    // Instruction fields, split once (Unprivileged §2.2 base formats, §2.3 immediates)
    logic [6:0]  Opcode;
    logic [4:0]  Rd;
    logic [2:0]  Funct3;
    logic [4:0]  Rs1;
    logic [4:0]  Rs2;
    logic [6:0]  Funct7;
    logic [4:0]  Funct5;                   // AMO funct5 (A extension, Instr[31:27])
    logic [11:0] CsrAddr;                  // SYSTEM csr field, Instr[31:20]
    logic [11:0] ImmI;
    logic [11:0] ImmS;
    logic [12:0] ImmB;
    logic [19:0] ImmU;
    logic [20:0] ImmJ;

    always_comb
    begin
        Opcode = InstructionD[6:0];
        Rd     = InstructionD[11:7];
        Funct3 = InstructionD[14:12];
        Rs1    = InstructionD[19:15];
        Rs2    = InstructionD[24:20];
        Funct7 = InstructionD[31:25];
        Funct5 = InstructionD[31:27];
        CsrAddr = InstructionD[31:20];
        ImmI   = InstructionD[31:20];
        ImmS   = {InstructionD[31:25], InstructionD[11:7]};
        ImmB   = {InstructionD[31], InstructionD[7], InstructionD[30:25], InstructionD[11:8], 1'b0};
        ImmU   = InstructionD[31:12];
        ImmJ   = {InstructionD[31], InstructionD[19:12], InstructionD[20], InstructionD[30:21], 1'b0};
    end

    risc_control_unit #(.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.DATA_WIDTH(DATA_WIDTH)) CU(
        .opcode(opcodeD),
        .funct3(funct3D),
        .funct7(funct7D),
        .BranchD(BranchD),
        .Rs2(gpr_t'(Rs2)),
        .Frm(Frm),
        .ALUControlD(ALUControlD),
        .ImmediateD(ImmediateD),
        .UpperD(UpperD),
        .AuipcD(AuipcD),
        .RegWriteD(RegWriteD),
        .CsrOperationD(CsrOperationD),
        .SelectorD(SelectorD),
        .MemWriteD(MemWriteD),
        .MemReadD(MemReadD),
        .ALUSrcD(ALUSrcD),
        .StoreD(StoreD),
        .CsrAccessD(CsrAccessD),
        .MModeD(MModeD),
        .JumpD(JumpD),
        .JalrD(JalrD),
        .WordOpD(WordOpD),
        .AmoD(AmoD),
        .FenceID(FenceID),
        .IllegaleInstructionD(IllegaleInstructionD),
        .FPUControlD(FPUControlD),
        .MoveOperationD(MoveOperationD),
        .FPURegWriteD(FPURegWriteCU),
        .FPUValidD(FPUValidD),
        .FpLoadD(FpLoadD),
        .FpStoreD(FpStoreD)
    );

    risc_reg_file #(.DATA_WIDTH(DATA_WIDTH),.ADDR_WIDTH(REG_ADDR_W)) RF(
        .clk(clk),
        .rst(rst),
        .Rs1(Rs1D),
        .Rs2(Rs2D),
        .Rd(RdW),
        .WData(ResultW),
        .WE(RegWriteW),
        .RD1(RD1D),
        .RD2(RD2D)
    );

    fp_reg_file #(.DATA_WIDTH(FLP_WIDTH),.ADDR_WIDTH(REG_ADDR_W)) FPRF(
        .clk(clk),
        .rst(rst),
        .Rs1(Rs1FD),
        .Rs2(Rs2FD),
        .Rs3(Rs3FD),
        .Rd(RdFW),
        .WData(FPUOutW),
        .WE(FPURegWriteW),
        .RD1(RD1FD), 
        .RD2(RD2FD),
        .RD3(RD3FD)
    );

    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            ValidE <= 1'b0;
            FetchExcE <= 1'b0;
            FetchExcCauseE <= InstrAccessFault;
            FetchExcHiE <= 1'b0;
            IsCompressedE <= 1'b0;
            Rs1E <= zero;
            Rs2E <= zero;
            RdE <= zero;
            ALUControlE <= ADD;
            RD1E <= 'b0;
            RD2E <= 'b0;
            SignImmE <= 'b0;
            PCBranchE <= 'b0;
            funct3E <= 'b0;
            RegWriteE <= 'b0;
            SelectorE <= ALUToReg; // Default selector
            MemWriteE <= 'b0;
            MemReadE <= 'b0;
            BranchE <= 'b0;
            ALUSrcE <= 'b0;
            AuipcE <= 'b0;
            WordOpE <= 'b0;
            AmoE <= 'b0;
            AmoOpE <= AMO_ADD;
            JumpE <= 'b0;
            JalrE <= 'b0;
            CsrOperationE <= csrrw; // Default value for CSR operation
            CsrAccessE <= 0; // Default value for CSR access
            CsrIndexE <= mstatus; // Default CSR index
            PCPlus4E <= 'b0; // Default PCPlus4 value
            MRetE <= 0;
            SRetE <= 0;
            FenceIE <= 0;
            WfiE <= 0;
            SFenceVmaE <= 0;
            EcallE <= 0;
            EbreakE <= 0;
            IllegaleInstructionE <= 0;
            RdFE <= f0;
            RD1FE <= 'b0;
            RD2FE <= 'b0;
            RD3FE <= 'b0;
            Rs3FE <= f0;
            FpLoadE <= 1'b0;
            FpStoreE <= 1'b0;
            FPUControlE <= NOOPERATION;
            RoundModeE <= RNE;
            MoveOperationE <= FPUToFPU;
            FPURegWriteE <= 1'b0;
            Rs1FE <= f0;
            Rs2FE <= f0;
            FPUValidE <= 1'b0;
        end
        else if(FlushE)
        begin
            ValidE <= 1'b0;
            FetchExcE <= 1'b0;
            FetchExcHiE <= 1'b0;
            IsCompressedE <= 1'b0;
            Rs1E <= zero;
            Rs2E <= zero;
            RdE <= zero;
            ALUControlE <= ADD;
            RD1E <= 'b0;
            RD2E <= 'b0;
            SignImmE <= 'b0;
            PCBranchE <= 'b0;
            funct3E <= 'b0;
            RegWriteE <= 'b0;
            SelectorE <= ALUToReg;
            MemWriteE <= 'b0;
            MemReadE <= 'b0;
            BranchE <= 'b0;
            ALUSrcE <= 'b0;
            AuipcE <= 'b0;
            WordOpE <= 'b0;
            AmoE <= 'b0;
            AmoOpE <= AMO_ADD;
            CsrIndexE <= mstatus; // Reset CSR index
            JumpE <= 'b0;
            JalrE <= 'b0;
            CsrOperationE <= csrrw; // Reset CSR operation
            CsrAccessE <= 0; // Reset CSR access
            PCPlus4E <= 'b0;
            MRetE <= 0;
            SRetE <= 0;
            FenceIE <= 0;
            WfiE <= 0;
            SFenceVmaE <= 0;
            EcallE <= 0;
            EbreakE <= 0;
            IllegaleInstructionE <= 0;
            RdFE <= f0;
            RD1FE <= 'b0;
            RD2FE <= 'b0;
            RD3FE <= 'b0;
            Rs3FE <= f0;
            FpLoadE <= 1'b0;
            FpStoreE <= 1'b0;
            FPUControlE <= NOOPERATION;
            RoundModeE <= RNE;
            MoveOperationE <= FPUToFPU;
            FPURegWriteE <= 1'b0;
            Rs1FE <= f0;
            Rs2FE <= f0;
            FPUValidE <= 1'b0;
        end
        else if(!StallE)
        begin
            ValidE <= ValidD;
            FetchExcE <= FetchExcD;
            FetchExcCauseE <= FetchExcCauseD;
            FetchExcHiE <= FetchExcHiD;
            IsCompressedE <= IsCompressedD;
            Rs1E <= Rs1D;
            Rs2E <= Rs2D;
            RdE <= RdD;
            ALUControlE <= ALUControlD;
            RD1E <= RD1D;
            RD2E <= RD2D;
            SignImmE <= SignImmD;
            PCBranchE <= PCBranchD;
            funct3E <= funct3D;
            RegWriteE <= RegWriteD;
            SelectorE <= SelectorD;
            MemWriteE <= MemWriteD;
            MemReadE <= MemReadD;
            BranchE <= BranchD;
            ALUSrcE <= ALUSrcD;
            AuipcE <= AuipcD;
            WordOpE <= WordOpD;
            AmoE <= AmoD;
            AmoOpE <= AmoOpD;
            JumpE <= JumpD;
            JalrE <= JalrD;
            CsrOperationE <= CsrOperationD; // Pass CSR operation to the next stage
            CsrAccessE <= CsrAccessD; // Pass CSR access to the next stage
            CsrIndexE <= CsrIndexD; // Pass CSR index to the next stage
            PCPlus4E <= PCPlus4D;
            MRetE <= MRetD;
            SRetE <= SRetD;
            FenceIE <= FenceID;
            WfiE <= WfiD;
            SFenceVmaE <= SFenceVmaD;
            EcallE <= EcallD;
            EbreakE <= EbreakD;
            IllegaleInstructionE <= IllegaleInstructionD || SystemIllegalD || CsrReadOnlyWriteD || (FpInsnD && FsOff);   // Priv §3.1.6.7
            RdFE <= RdFD;
            RD1FE <= RD1FD;
            RD2FE <= RD2FD;
            RD3FE <= RD3FD;
            Rs3FE <= Rs3FD;
            FpLoadE <= FpLoadD;
            FpStoreE <= FpStoreD;
            FPUControlE <= FPUControlD;
            RoundModeE <= RoundModeD;
            MoveOperationE <= MoveOperationD;
            FPURegWriteE <= FPURegWriteD;
            Rs1FE <= Rs1FD;
            Rs2FE <= Rs2FD;
            FPUValidE <= FPUValidD;
        end
        else
        begin
            // Held in EX: follow write-back, so the operands stay right after the
            // producer leaves WB and forwarding ends (an instruction held behind WFI)
            if(RegWriteW && (RdW != zero) && (RdW == Rs1E))
                RD1E <= ResultW;
            if(RegWriteW && (RdW != zero) && (RdW == Rs2E))
                RD2E <= ResultW;
        end
    end
    
    
    // Register fields. rs1/rs2 read as x0 when the format has no such field
    // (the bits belong to an immediate), so no false forwarding or stall can
    // come from them. FPR indices are always the raw fields.
    always_comb
    begin
        Rs1D = gpr_t'(Rs1);
        Rs2D = gpr_t'(Rs2);
        RdD  = gpr_t'(Rd);
        if((opcodeD == LUI) || (opcodeD == AUIPC) || (opcodeD == JAL) || (opcodeD == MISC_MEM))
            Rs1D = zero;
        if(!((opcodeD == R_TYPE) || (opcodeD == OP_32) || (opcodeD == S_TYPE) || (opcodeD == B_TYPE) || (opcodeD == AMO)))
            Rs2D = zero;

        Rs1FD = fpr_t'(Rs1);
        Rs2FD = fpr_t'(Rs2);
        Rs3FD = fpr_t'(Funct5);
        RdFD  = fpr_t'(Rd);
    end


    // FPR write: FPU results and FLW; FPR read: FPU operations and FSW (Unpriv §20)
    always_comb
    begin
        FPUD = (opcodeD == FLOATING_PT) || (opcodeD inside {FMADD, FMSUB, FNMSUB, FNMADD});
        FpInsnD = FPUD || FpLoadD || FpStoreD;
        FpReadsD = FPUD || FpStoreD;
        FPURegWriteD = FPURegWriteCU || FpLoadD;
    end


    // Immediates per format, sign-extended to XLEN
    always_comb
    begin
        SignImmD = '0;
        if(ImmediateD)
            SignImmD = {{(DATA_WIDTH-12){ImmI[11]}}, ImmI};
        else if(UpperD)
            SignImmD = {{(DATA_WIDTH-32){ImmU[19]}}, ImmU, 12'b0};
        else if(BranchD)
            SignImmD = {{(DATA_WIDTH-13){ImmB[12]}}, ImmB};
        else if(StoreD)
            SignImmD = {{(DATA_WIDTH-12){ImmS[11]}}, ImmS};
        else if(JumpD)
            SignImmD = {{(DATA_WIDTH-21){ImmJ[20]}}, ImmJ};
    end

    // PC-relative target: branches, JAL and AUIPC use PC + immediate
    always_comb
    begin
        if (IsCompressedD)
        begin
            PCD = PCPlus4D - DATA_WIDTH'(2);
        end
        else
        begin
            PCD = PCPlus4D - DATA_WIDTH'(4);
        end
        PCBranchD = PCD + SignImmD;
    end

    // Writing a read-only CSR (address bits [11:10] == 2'b11) is an illegal
    // instruction. CSRRW/CSRRWI always write; the set/clear forms write only
    // when rs1 / uimm is non-zero.
    always_comb
    begin
        CsrReadOnlyWriteD = CsrAccessD && (CsrAddr[11:10] == 2'b11) &&
                            (
                                (CsrOperationD == csrrw) || 
                                (CsrOperationD == csrrwi) ||
                                (Rs1 != '0)
                            );
    end

    always_comb
    begin
        opcodeD = opcode_t'(Opcode);
        funct3D = Funct3;
        funct7D = Funct7;
        AmoOpD = amo_op_t'(Funct5);
        CsrOperationD = csr_t'(Funct3);
        CsrIndexD = csr_index_t'(CsrAddr); // Extract CSR index from instruction
        RoundModeD = round_mode_t'(Funct3);
    end

    // SYSTEM with funct3 = 000: ECALL, EBREAK, MRET, SRET and WFI;
    // rs1 and rd must be zero, any other encoding is illegal. SFENCE.VMA
    // (rs1, rs2 ignored: always a full flush) only needs rd = 0; its
    // privilege rules are checked in csr_file.
    always_comb
    begin
        MRetD = 0;
        SRetD = 0;
        WfiD = 0;
        SFenceVmaD = 0;
        EcallD = 0;
        EbreakD = 0;
        SystemIllegalD = 0;
        if(MModeD)
        begin
            if(Funct7 == 7'b0001001 && Rd == '0)
                SFenceVmaD = 1;
            else if({Rs1, Funct3, Rd} != '0)
                SystemIllegalD = 1;
            else if(CsrAddr == 12'b0011_0000_0010)
                MRetD = 1;
            else if(CsrAddr == 12'b0001_0000_0010)
                SRetD = 1;
            else if(CsrAddr == 12'b0000_0000_0000)
                EcallD = 1;
            else if(CsrAddr == 12'b0000_0000_0001)
                EbreakD = 1;
            else if(CsrAddr == 12'b0001_0000_0101)
                WfiD = 1;
            else
                SystemIllegalD = 1;
        end
    end

endmodule

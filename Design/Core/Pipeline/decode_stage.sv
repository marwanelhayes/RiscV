import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_processor as Decode and in decode_top as DUT.
module decode_stage
#(
    parameter int DATA_WIDTH = 32,
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int FLP_WIDTH = 64,
    parameter int REG_ADDR_W = 5
)
(
    input clk,
    input rst,

    input ifid_t IfIdD,

    input gpr_t RdW,
    input RegWriteW,
    input signed [DATA_WIDTH-1:0] ResultW,
    input fpr_t RdFW,
    input [FLP_WIDTH-1:0] FPUOutW,
    input FPURegWriteW,
    input [2:0] Frm,
    input FsOff,

    input FlushE,
    input StallE,

    output idex_t IdExE,
    output gpr_t Rs1D,
    output gpr_t Rs2D,
    output fpr_t Rs1FD,
    output fpr_t Rs2FD,
    output fpr_t Rs3FD,
    output logic FpReadsD
);

    logic signed [DATA_WIDTH-1:0] RD1D;
    logic signed [DATA_WIDTH-1:0] RD2D;

    logic [FLP_WIDTH-1:0] RD1FD;
    logic [FLP_WIDTH-1:0] RD2FD;
    logic [FLP_WIDTH-1:0] RD3FD;

    logic signed [DATA_WIDTH-1:0] SignImmD;
    logic [DATA_WIDTH-1:0] PCD;
    logic [DATA_WIDTH-1:0] PCBranchD;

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
    flp_t FmtD;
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
    logic SystemIllegalD;
    logic IllegaleInstructionD;
    logic CsrReadOnlyWriteD;
    round_mode_t RoundModeD;
    move_operation_t MoveOperationD;
    logic FPURegWriteD;
    logic FPURegWriteCU;
    logic FPUValidD;
    logic FpLoadD;
    logic FpStoreD;
    logic FPUD;
    logic FpInsnD;

    logic [6:0]  Opcode;
    logic [4:0]  Rd;
    logic [2:0]  Funct3;
    logic [4:0]  Rs1;
    logic [4:0]  Rs2;
    logic [6:0]  Funct7;
    logic [4:0]  Funct5;
    logic [11:0] CsrAddr;
    logic [11:0] ImmI;
    logic [11:0] ImmS;
    logic [12:0] ImmB;
    logic [19:0] ImmU;
    logic [20:0] ImmJ;

    // Extracts the instruction fields and the I, S, B, U and J immediate bit fields from InstructionD.
    always_comb
    begin
        Opcode = IfIdD.InstructionD[6:0];
        Rd     = IfIdD.InstructionD[11:7];
        Funct3 = IfIdD.InstructionD[14:12];
        Rs1    = IfIdD.InstructionD[19:15];
        Rs2    = IfIdD.InstructionD[24:20];
        Funct7 = IfIdD.InstructionD[31:25];
        Funct5 = IfIdD.InstructionD[31:27];
        CsrAddr = IfIdD.InstructionD[31:20];
        ImmI   = IfIdD.InstructionD[31:20];
        ImmS   = {IfIdD.InstructionD[31:25], IfIdD.InstructionD[11:7]};
        ImmB   = {IfIdD.InstructionD[31], IfIdD.InstructionD[7], IfIdD.InstructionD[30:25], IfIdD.InstructionD[11:8], 1'b0};
        ImmU   = IfIdD.InstructionD[31:12];
        ImmJ   = {IfIdD.InstructionD[31], IfIdD.InstructionD[19:12], IfIdD.InstructionD[20], IfIdD.InstructionD[30:21], 1'b0};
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
        .FmtD(FmtD),
        .MoveOperationD(MoveOperationD),
        .FPURegWriteD(FPURegWriteCU),
        .FPUValidD(FPUValidD),
        .FpLoadD(FpLoadD),
        .FpStoreD(FpStoreD)
    );

    risc_reg_file #(.DATA_WIDTH(DATA_WIDTH)) RF(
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

    // Registers the decoded controls, operands and immediates into the ID/EX pipeline register, with forwarding of the write-back result.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            IdExE <= IDEX_RESET;
        end
        else if(FlushE)
        begin
            IdExE <= IDEX_RESET;
            IdExE.FetchExcCauseE <= IdExE.FetchExcCauseE;
        end
        else if(!StallE)
        begin
            IdExE.ValidE <= IfIdD.ValidD;
            IdExE.FetchExcE <= IfIdD.FetchExcD;
            IdExE.FetchExcCauseE <= IfIdD.FetchExcCauseD;
            IdExE.FetchExcHiE <= IfIdD.FetchExcHiD;
            IdExE.IsCompressedE <= IfIdD.IsCompressedD;
            IdExE.Rs1E <= Rs1D;
            IdExE.Rs2E <= Rs2D;
            IdExE.RdE <= RdD;
            IdExE.ALUControlE <= ALUControlD;
            IdExE.RD1E <= RD1D;
            IdExE.RD2E <= RD2D;
            IdExE.SignImmE <= SignImmD;
            IdExE.PCBranchE <= PCBranchD;
            IdExE.funct3E <= funct3D;
            IdExE.RegWriteE <= RegWriteD;
            IdExE.SelectorE <= SelectorD;
            IdExE.MemWriteE <= MemWriteD;
            IdExE.MemReadE <= MemReadD;
            IdExE.BranchE <= BranchD;
            IdExE.ALUSrcE <= ALUSrcD;
            IdExE.AuipcE <= AuipcD;
            IdExE.WordOpE <= WordOpD;
            IdExE.AmoE <= AmoD;
            IdExE.AmoOpE <= AmoOpD;
            IdExE.JumpE <= JumpD;
            IdExE.JalrE <= JalrD;
            IdExE.CsrOperationE <= CsrOperationD;
            IdExE.CsrAccessE <= CsrAccessD;
            IdExE.CsrIndexE <= CsrIndexD;
            IdExE.PCPlus4E <= IfIdD.PCPlus4D;
            IdExE.MRetE <= MRetD;
            IdExE.SRetE <= SRetD;
            IdExE.FenceIE <= FenceID;
            IdExE.WfiE <= WfiD;
            IdExE.SFenceVmaE <= SFenceVmaD;
            IdExE.EcallE <= EcallD;
            IdExE.EbreakE <= EbreakD;
            IdExE.IllegaleInstructionE <= IllegaleInstructionD || SystemIllegalD || CsrReadOnlyWriteD || (FpInsnD && FsOff);
            IdExE.RdFE <= RdFD;
            IdExE.RD1FE <= RD1FD;
            IdExE.RD2FE <= RD2FD;
            IdExE.RD3FE <= RD3FD;
            IdExE.Rs3FE <= Rs3FD;
            IdExE.FpLoadE <= FpLoadD;
            IdExE.FpStoreE <= FpStoreD;
            IdExE.FPUControlE <= FPUControlD;
            IdExE.FmtE <= FmtD;
            IdExE.RoundModeE <= RoundModeD;
            IdExE.MoveOperationE <= MoveOperationD;
            IdExE.FPURegWriteE <= FPURegWriteD;
            IdExE.Rs1FE <= Rs1FD;
            IdExE.Rs2FE <= Rs2FD;
            IdExE.FPUValidE <= FPUValidD;
        end
        else
        begin
            if(RegWriteW && (RdW != zero) && (RdW == IdExE.Rs1E))
                IdExE.RD1E <= ResultW;
            if(RegWriteW && (RdW != zero) && (RdW == IdExE.Rs2E))
                IdExE.RD2E <= ResultW;
        end
    end
    
    
    // Selects the register fields, reading x0 for rs1 or rs2 when the format has no such field.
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


    // Selects FPR write for FPU results, FLW and FLD and FPR read for FPU operations, FSW and FSD.
    always_comb
    begin
        FPUD = (opcodeD == FLOATING_PT) || (opcodeD inside {FMADD, FMSUB, FNMSUB, FNMADD});
        FpInsnD = FPUD || FpLoadD || FpStoreD;
        FpReadsD = FPUD || FpStoreD;
        FPURegWriteD = FPURegWriteCU || FpLoadD;
    end


    // Selects the sign-extended immediate of the instruction format.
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

    // Computes the PC of the instruction and its branch, JAL and AUIPC target as PC plus immediate.
    always_comb
    begin
        if (IfIdD.IsCompressedD)
        begin
            PCD = IfIdD.PCPlus4D - DATA_WIDTH'(2);
        end
        else
        begin
            PCD = IfIdD.PCPlus4D - DATA_WIDTH'(4);
        end
        PCBranchD = PCD + SignImmD;
    end

    // Flags a CSR instruction that writes a read-only CSR as illegal.
    always_comb
    begin
        CsrReadOnlyWriteD = CsrAccessD && (CsrAddr[11:10] == 2'b11) &&
                            (
                                (CsrOperationD == csrrw) || 
                                (CsrOperationD == csrrwi) ||
                                (Rs1 != '0)
                            );
    end

    // Casts the instruction fields to the opcode, funct, AMO, CSR and rounding-mode enumerations.
    always_comb
    begin
        opcodeD = opcode_t'(Opcode);
        funct3D = Funct3;
        funct7D = Funct7;
        AmoOpD = amo_op_t'(Funct5);
        CsrOperationD = csr_t'(Funct3);
        CsrIndexD = csr_index_t'(CsrAddr);
        RoundModeD = round_mode_t'(Funct3);
    end

    // Decodes SYSTEM with funct3 = 000 into ECALL, EBREAK, MRET, SRET, WFI and SFENCE.VMA and flags illegal encodings.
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

// Used by fetch_stage, decode_stage, execute_stage, memory_stage, wb_stage, riscv_processor and the stage testbenches.
package pipe_pkg;
    import shared_pkg::*;

    typedef struct packed {
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4D;
        logic [INSTR_WIDTH-1:0]             InstructionD;
        logic                               IsCompressedD;
        logic                               ValidD;
        logic                               FetchExcD;
        logic                               FetchExcHiD;
        exc_cause_t                         FetchExcCauseD;
    } ifid_t;

    typedef struct packed {
        logic                               ValidE;
        logic                               FetchExcE;
        exc_cause_t                         FetchExcCauseE;
        logic                               FetchExcHiE;
        logic                               IsCompressedE;
        gpr_t                               Rs1E;
        gpr_t                               Rs2E;
        gpr_t                               RdE;
        alu_operation_t                     ALUControlE;
        logic signed [FINAL_DATA_WIDTH-1:0] RD1E;
        logic signed [FINAL_DATA_WIDTH-1:0] RD2E;
        logic signed [FINAL_DATA_WIDTH-1:0] SignImmE;
        logic [FINAL_DATA_WIDTH-1:0]        PCBranchE;
        logic [2:0]                         funct3E;
        logic                               RegWriteE;
        selector_t                          SelectorE;
        logic                               MemWriteE;
        logic                               MemReadE;
        logic                               BranchE;
        logic                               ALUSrcE;
        logic                               AuipcE;
        logic                               WordOpE;
        logic                               AmoE;
        amo_op_t                            AmoOpE;
        logic                               JumpE;
        logic                               JalrE;
        csr_t                               CsrOperationE;
        logic                               CsrAccessE;
        csr_index_t                         CsrIndexE;
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4E;
        logic                               MRetE;
        logic                               SRetE;
        logic                               FenceIE;
        logic                               WfiE;
        logic                               SFenceVmaE;
        logic                               EcallE;
        logic                               EbreakE;
        logic                               IllegaleInstructionE;
        fpr_t                               RdFE;
        logic [FINAL_FLP_WIDTH-1:0]         RD1FE;
        logic [FINAL_FLP_WIDTH-1:0]         RD2FE;
        logic [FINAL_FLP_WIDTH-1:0]         RD3FE;
        fpr_t                               Rs3FE;
        logic                               FpLoadE;
        logic                               FpStoreE;
        fpu_operation_t                     FPUControlE;
        flp_t                               FmtE;
        round_mode_t                        RoundModeE;
        move_operation_t                    MoveOperationE;
        logic                               FPURegWriteE;
        fpr_t                               Rs1FE;
        fpr_t                               Rs2FE;
        logic                               FPUValidE;
    } idex_t;

    typedef struct packed {
        logic                               ValidM;
        logic                               FenceIM;
        logic                               RegWriteM;
        selector_t                          SelectorM;
        logic                               MemWriteM;
        logic                               MemReadM;
        logic                               AmoM;
        amo_op_t                            AmoOpM;
        logic signed [FINAL_DATA_WIDTH-1:0] ALUOutM;
        logic signed [FINAL_DATA_WIDTH-1:0] WriteDataM;
        gpr_t                               RdM;
        logic [2:0]                         funct3M;
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4M;
        logic                               IsCompressedM;
        logic                               FpLoadM;
        logic [63:0]                        FpStoreDataM;
        fflags_t                            FpFlagsM;
        fpr_t                               RdFM;
        logic [63:0]                        FPUOutM;
        logic                               FPURegWriteM;
        move_operation_t                    MoveOperationM;
    } exmem_t;

    typedef struct packed {
        logic                               ValidW;
        logic signed [FINAL_DATA_WIDTH-1:0] ReadDataW;
        logic                               RegWriteW;
        selector_t                          SelectorW;
        gpr_t                               RdW;
        logic signed [FINAL_DATA_WIDTH-1:0] ALUOutW;
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4W;
        logic [FINAL_DATA_WIDTH-1:0]        CsrOutW;
        fpr_t                               RdFW;
        logic [FINAL_FLP_WIDTH-1:0]         FPUOutW;
        move_operation_t                    MoveOperationW;
        logic                               FPURegWriteW;
    } memwb_t;

    localparam ifid_t IFID_RESET = '{
        PCPlus4D: '0, InstructionD: 32'h0000_0013, IsCompressedD: 1'b0, ValidD: 1'b0, FetchExcD: 1'b0, FetchExcHiD: 1'b0,
        FetchExcCauseD: InstrAccessFault};

    localparam idex_t IDEX_RESET = '{
        ValidE: 1'b0, FetchExcE: 1'b0, FetchExcCauseE: InstrAccessFault, FetchExcHiE: 1'b0, IsCompressedE: 1'b0,
        Rs1E: zero, Rs2E: zero, RdE: zero, ALUControlE: ADD, RD1E: '0, RD2E: '0, SignImmE: '0, PCBranchE: '0,
        funct3E: '0, RegWriteE: 1'b0, SelectorE: ALUToReg, MemWriteE: 1'b0, MemReadE: 1'b0, BranchE: 1'b0,
        ALUSrcE: 1'b0, AuipcE: 1'b0, WordOpE: 1'b0, AmoE: 1'b0, AmoOpE: AMO_ADD, JumpE: 1'b0, JalrE: 1'b0,
        CsrOperationE: csrrw, CsrAccessE: 1'b0, CsrIndexE: mstatus, PCPlus4E: '0, MRetE: 1'b0, SRetE: 1'b0,
        FenceIE: 1'b0, WfiE: 1'b0, SFenceVmaE: 1'b0, EcallE: 1'b0, EbreakE: 1'b0, IllegaleInstructionE: 1'b0,
        RdFE: f0, RD1FE: '0, RD2FE: '0, RD3FE: '0, Rs3FE: f0, FpLoadE: 1'b0, FpStoreE: 1'b0,
        FPUControlE: NOOPERATION, FmtE: SINGLE, RoundModeE: RNE, MoveOperationE: FPUToFPU, FPURegWriteE: 1'b0,
        Rs1FE: f0, Rs2FE: f0, FPUValidE: 1'b0};

    localparam exmem_t EXMEM_RESET = '{
        ValidM: 1'b0, FenceIM: 1'b0, RegWriteM: 1'b0, SelectorM: ALUToReg, MemWriteM: 1'b0, MemReadM: 1'b0,
        AmoM: 1'b0, AmoOpM: AMO_ADD, ALUOutM: '0, WriteDataM: '0, RdM: zero, funct3M: '0, PCPlus4M: '0,
        IsCompressedM: 1'b0, FpLoadM: 1'b0, FpStoreDataM: '0, FpFlagsM: '0, RdFM: f0, FPUOutM: '0,
        FPURegWriteM: 1'b0, MoveOperationM: FPUToFPU};

    localparam memwb_t MEMWB_RESET = '{
        ValidW: 1'b0, ReadDataW: '0, RegWriteW: 1'b0, SelectorW: ALUToReg, RdW: zero, ALUOutW: '0, PCPlus4W: '0,
        CsrOutW: '0, RdFW: f0, FPUOutW: '0, MoveOperationW: FPUToFPU, FPURegWriteW: 1'b0};
endpackage

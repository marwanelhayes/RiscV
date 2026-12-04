// =============================================================================
// riscv_processor.sv
// -----------------------------------------------------------------------------
// Top-level RISC-V 5-stage pipeline processor module.
//
// Responsibilities:
//   - Instantiate all five pipeline stages (Fetch, Decode, Execute, Memory, WB)
//   - Connect pipeline inter-stage signals
//   - Instantiate hazard detection and forwarding unit
//   - Manage external interrupt inputs
//   - Provide complete processor interface
//   - One AXI4 master port: I-cache reads and the D side share it (axi_arbiter)
//
// Instantiates:
//   - fetch_stage: instruction fetch
//   - decode_stage: instruction decode
//   - execute_stage: ALU and FPU execution
//   - memory_stage: data memory access
//   - wb_stage: write-back and PC update
//   - hazard_unit: hazard detection and forwarding
//   - axi_arbiter: merges the I-cache and D side into one AXI4 master
// =============================================================================
import shared_pkg::*;

module riscv_processor
#(
    parameter int              DATA_WIDTH            = FINAL_DATA_WIDTH,           // XLEN: 32 or 64
    parameter int              ADDR_WIDTH            = FINAL_ADDR_WIDTH,           // Physical address width
    parameter int              ALU_SUB_CONTROL_WIDTH = FINAL_ALU_SUB_CONTROL_WIDTH,
    parameter int              STAGES                = FINAL_FPU_STAGES,
    parameter int              CACHE_TOTAL_LINES     = shared_pkg::CACHE_TOTAL_LINES,
    parameter int              CACHE_WAY             = shared_pkg::CACHE_WAY,
    parameter int              CACHE_LINE_WORDS      = shared_pkg::CACHE_LINE_WORDS,
    parameter bit              ICACHE_READ_ONLY      = shared_pkg::ICACHE_READ_ONLY,
    parameter bit              DCACHE_READ_ONLY      = shared_pkg::DCACHE_READ_ONLY,
    parameter int              CACHE_AXI_SIZE        = shared_pkg::CACHE_AXI_SIZE,
    parameter pma_map_t        PMA_MAP               = BENCH_MAP,                  // Platform memory map (PMA)
    parameter logic     [63:0] RESET_VECTOR          = BENCH_RESET_VECTOR,         // First fetch after reset
    parameter flp_t            PRECISION             = FINAL_PRECISION,            // FPU precision
    parameter int              INSTR_W               = shared_pkg::INSTR_WIDTH,    // Instructions are 32-bit at any XLEN
    parameter int              REG_ADDR_W            = shared_pkg::REG_ADDR_WIDTH, // Register index width
    parameter int              TLB_COUNT             = TLB_ENTRIES,                // ITLB and DTLB entries each
    parameter int              PMP_COUNT             = PMP_ENTRIES,                // PMP entries
    parameter int              PMPADDR_W             = PMP_ADDR_W,                 // pmpaddr width: 32 / 54
    parameter int              ASID_W                = MMU_ASID_W,                 // ASIDMAX: 9 / 16
    parameter int              VPN_W                 = MMU_VPN_W,                  // widest VPN: 20 / 45
    parameter int              VPN_IDX_W             = MMU_IDX_W,                  // VPN bits per level: 10 / 9
    parameter int              PPN_W                 = MMU_PPN_W,                  // PTE PPN bits: 22 / 44
    parameter int              PTE_OFF_W             = MMU_PTE_OFF_W               // log2 of the PTE size in bytes: 2 / 3
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input                                   clk,
    input                                   rst,

    // ─── External interrupt inputs ─────────────────────────────────────────────
    input                                   ExternalInterrupt,  // External hardware interrupt
    input                                   TimerInterrupt,     // Timer interrupt
    input                                   SoftwareInterrupt,  // Software interrupt
    input                                   SExternalInterrupt, // Supervisor external interrupt (PLIC context 1)
    input              [63:0]               MTime,              // Machine timer (time/timeh CSRs)

    // ─── AXI4 master port (I-cache and D side merged by axi_arbiter) ──────────
    output logic       [ADDR_WIDTH-1:0]     MAWAddr,
    output logic       [7:0]                MAWLen,
    output logic       [CACHE_AXI_SIZE-1:0] MAWSize,
    output axi_burst_t                      MAWBurst,
    output logic                            MAWValid,
    input  logic                            MAWReady,
    output logic       [DATA_WIDTH-1:0]     MWData,
    output logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                            MWLast,
    output logic                            MWValid,
    input  logic                            MWReady,
    output logic                            MBReady,
    input  axi_resp_t                       MBResp,
    input  logic                            MBValid,
    output logic       [ADDR_WIDTH-1:0]     MARAddr,
    output logic       [7:0]                MARLen,
    output logic       [CACHE_AXI_SIZE-1:0] MARSize,
    output axi_burst_t                      MARBurst,
    output logic                            MARValid,
    input  logic                            MARReady,
    output logic                            MRReady,
    input  logic       [DATA_WIDTH-1:0]     MRRData,
    input  axi_resp_t                       MRRResp,
    input  logic                            MRRLast,
    input  logic                            MRRValid
);

    localparam int  FLP_WIDTH          = (PRECISION == SINGLE) ? 32 : 64;   // FLEN

    // ─── Cache AXI channels in front of the arbiter ──────────────────────────
    logic [ADDR_WIDTH-1:0]     IMAWAddr;
    logic [7:0]                IMAWLen;
    logic [CACHE_AXI_SIZE-1:0] IMAWSize;
    axi_burst_t            IMAWBurst;
    logic                      IMAWValid;
    logic                      IMAWReady;
    logic [DATA_WIDTH-1:0]     IMWData;
    logic [(DATA_WIDTH/8)-1:0] IMWStrb;
    logic                      IMWLast;
    logic                      IMWValid;
    logic                      IMWReady;
    logic                      IMBReady;
    axi_resp_t             IMBResp;
    logic                      IMBValid;
    logic [ADDR_WIDTH-1:0]     IMARAddr;
    logic [7:0]                IMARLen;
    logic [CACHE_AXI_SIZE-1:0] IMARSize;
    axi_burst_t            IMARBurst;
    logic                  IMARValid;
    logic                  IMARReady;
    logic                  IMRReady;
    logic [DATA_WIDTH-1:0] IMRRData;
    axi_resp_t             IMRRResp;
    logic                      IMRRLast;
    logic                      IMRRValid;
    logic [ADDR_WIDTH-1:0]     DMAWAddr;
    logic [7:0]                DMAWLen;
    logic [CACHE_AXI_SIZE-1:0] DMAWSize;
    axi_burst_t            DMAWBurst;
    logic                      DMAWValid;
    logic                      DMAWReady;
    logic [DATA_WIDTH-1:0]     DMWData;
    logic [(DATA_WIDTH/8)-1:0] DMWStrb;
    logic                      DMWLast;
    logic                      DMWValid;
    logic                      DMWReady;
    logic                      DMBReady;
    axi_resp_t             DMBResp;
    logic                      DMBValid;
    logic [ADDR_WIDTH-1:0]     DMARAddr;
    logic [7:0]                DMARLen;
    logic [CACHE_AXI_SIZE-1:0] DMARSize;
    axi_burst_t            DMARBurst;
    logic                  DMARValid;
    logic                  DMARReady;
    logic                  DMRReady;
    logic [DATA_WIDTH-1:0] DMRRData;
    axi_resp_t             DMRRResp;
    logic DMRRLast;
    logic DMRRValid;

    // ─── IF stage interconnects ───────────────────────────────────────────────
    wire [DATA_WIDTH-1:0] PCF;          // Program counter (fetch)
    wire [DATA_WIDTH-1:0] PCPlus4F;     // PC + 4 (next sequential)
    wire                  CacheHitF;    // Cache hit signal for stalling logic
    wire                  StallF;       // Hold the PC

    // ─── ID stage interconnects ───────────────────────────────────────────────
    wire [DATA_WIDTH-1:0] PCPlus4D;             // PC+4 to decode
    wire [INSTR_W-1:0]    InstructionD;         // Fetched instruction
    wire                  ValidD;               // IF/ID holds a real instruction
    wire                  FetchExcD, FetchExcE; // Fetch access fault in IF/ID, ID/EX
    exc_cause_t FetchExcCauseD, FetchExcCauseE;
    wire DataExcM;                          // Data access fault of the M instruction
    exc_cause_t DataExcCauseM;
    wire StallD;                            // Stall decode stage
    wire FlushD;                            // Flush decode stage
    gpr_t Rs1D;                             // Source register 1 (decode)
    gpr_t Rs2D;                             // Source register 2 (decode)

    // ─── EX stage interconnects ───────────────────────────────────────────────
    wire                         ValidE;    // ID/EX holds a real instruction
    wire signed [DATA_WIDTH-1:0] RD1E;      // GPR rs1 value
    wire signed [DATA_WIDTH-1:0] RD2E;      // GPR rs2 value
    wire signed [DATA_WIDTH-1:0] SignImmE;  // Sign-extended immediate
    wire        [DATA_WIDTH-1:0] PCBranchE; // PC + immediate
    wire        [DATA_WIDTH-1:0] PCTargetE; // Branch/jump target (JALR included)
    wire        [DATA_WIDTH-1:0] PCPlus4E;  // PC+4 to execute
    wire                         JumpE;     // Jump instruction flag
    wire                         JalrE;     // Jump target from rs1
    wire                         ALUSrcE;   // ALU operand B select
    wire                         AuipcE;    // ALU operand A is the PC
    wire                         WordOpE;   // RV64 32-bit operation
    wire                         AmoE;      // A extension instruction
    amo_op_t AmoOpE;                        // A extension operation
    wire [2:0] ForwardAE;                  // Forwarding select A
    wire [2:0] ForwardBE;                  // Forwarding select B
    wire       StallE;                     // Hold execute stage
    wire       FlushE;                     // Flush execute stage
    wire       RegWriteE;                  // Register write enable
    selector_t SelectorE;                  // Write-back select
    wire MemWriteE;                        // Memory write enable
    wire MemReadE;                         // Memory read enable
    gpr_t Rs1E;                             // Source register 1 (execute)
    gpr_t Rs2E;                             // Source register 2 (execute)
    gpr_t RdE;                              // Destination register
    alu_operation_t ALUControlE;            // ALU operation select
    wire       BranchE;                    // Branch instruction flag
    wire [2:0] funct3E;                    // funct3 field
    wire       PCSrcE;                     // Branch/jump taken
    wire       CsrAccessE;                 // CSR access enable
    csr_t CsrOperationE;                   // CSR operation type
    csr_index_t CsrIndexE;                 // CSR register index
    wire IllegaleInstructionE;             // Illegal instruction flag
    wire MRetE;                            // MRET instruction flag
    wire SRetE;                            // SRET instruction flag
    wire FenceIE;                          // Instruction-fetch fence
    wire FenceIStartE;                     // Accepted fence flushes younger instructions
    wire WfiE;                             // WFI instruction flag
    wire SFenceVmaE;                       // SFENCE.VMA instruction flag
    wire WfiStallE;                        // Hold EX after WFI until an interrupt is pending
    wire EcallE;                           // ECALL instruction flag
    wire EbreakE;                          // EBREAK instruction flag
    fpr_t RdFE;                             // FPR destination index
    wire [FLP_WIDTH-1:0] RD1FE;           // FPR rs1 value
    wire [FLP_WIDTH-1:0] RD2FE;           // FPR rs2 value
    fpu_operation_t FPUControlE;           // FPU operation type
    round_mode_t RoundModeE;               // Rounding mode
    wire FPURegWriteE;                     // FPR write enable
    move_operation_t MoveOperationE;       // FPU move operation
    fpr_t Rs1FE;                           // FPR source 1 index
    fpr_t Rs2FE;                           // FPR source 2 index
    wire [1:0] ForwardFloatingAE;          // FPU forwarding select A
    wire [1:0] ForwardFloatingBE;          // FPU forwarding select B
    wire       FPUValidE;                  // Valid FPU operation
    wire       FPUBusyE;                   // FPU busy flag
    wire       FPUDoneE;                   // FPU result valid
    wire       DivWaitE;                   // Divide in EX, result not ready

    // ─── MEM stage interconnects ──────────────────────────────────────────────
    wire                         ValidM;            // EX/MEM holds a real instruction
    wire                         FenceIM;           // Instruction-fetch fence in MEM
    wire                         FenceIBusyM;       // FENCE.I maintenance in progress
    wire                         FenceIRestartM;    // Refetch from PCPlus4M
    wire                         CPUInvalidateAll;  // Invalidate I-cache after D-cache write-back
    wire                         CPUInvalidateDone; // I-cache invalidation complete
    wire                         StallM;            // Hold EX/MEM
    wire                         FlushM;            // Bubble into EX/MEM
    wire signed [DATA_WIDTH-1:0] ALUOutM;           // ALU result
    wire signed [DATA_WIDTH-1:0] WriteDataM;        // Data to store
    wire        [2:0]            funct3M;           // funct3 field
    gpr_t RdM;                                // Destination register
    wire RegWriteM;                           // Register write enable
    wire MemWriteM;                           // Memory write enable
    wire MemReadM;                            // Memory read enable
    wire AmoM;                                // A extension instruction
    amo_op_t AmoOpM;                          // A extension operation
    wire [DATA_WIDTH-1:0] CsrOutM;            // CSR read data
    selector_t SelectorM;                     // Write-back select
    wire [DATA_WIDTH-1:0] PCPlus4M;           // PC+4 to memory
    fpr_t RdFM;                               // FPR destination
    wire                 OverflowM;          // FPU overflow flag
    wire                 UnderflowM;         // FPU underflow flag
    wire                 NaNM;               // FPU NaN flag
    wire                 InfM;               // FPU infinity flag
    wire                 ZeroM;              // FPU zero flag
    wire                 InvalidDivM;        // Invalid division flag
    wire [FLP_WIDTH-1:0] FPUOutM;            // FPU result
    wire                 FPURegWriteM;       // FPR write enable
    move_operation_t MoveOperationM;          // FPU move operation
    wire CacheHitM;                           // Cache hit signal for stalling logic

    // ─── WB stage interconnects ───────────────────────────────────────────────
    wire                         ValidW;      // MEM/WB holds a real instruction
    wire                         FlushW;      // Bubble into MEM/WB
    wire                         StallW;      // Hold MEM/WB
    wire signed [DATA_WIDTH-1:0] ReadDataW;   // Loaded data from memory
    wire signed [DATA_WIDTH-1:0] ALUOutW;     // ALU result to WB
    wire signed [DATA_WIDTH-1:0] ResultW;     // Final write-back result
    wire        [DATA_WIDTH-1:0] CsrOutW;     // CSR data to WB
    gpr_t RdW;                                // Destination register
    selector_t SelectorW;                     // Write-back select
    wire                  RegWriteW;          // Register write enable
    wire [DATA_WIDTH-1:0] PCPlus4W;           // PC+4 to WB
    fpr_t RdFW;                               // FPR destination
    wire [FLP_WIDTH-1:0] FPUOutW;             // FPU result to WB
    move_operation_t MoveOperationW;          // FPU move operation
    wire FPURegWriteW;                        // FPR write enable
    wire OverflowW;                           // FPU overflow flag
    wire UnderflowW;                          // FPU underflow flag
    wire NaNW;                                // FPU NaN flag
    wire InfW;                                // FPU infinity flag
    wire ZeroW;                               // FPU zero flag
    wire InvalidDivW;                         // Invalid division flag

    // ─── Trap and control interconnects ──────────────────────────────────────
    wire TrapTakenM;
    wire TrapPendingM;
    priv_mode_t PrivMode, DataMode;
    wire [7:0]           PmpCfg     [PMP_COUNT];
    wire [PMPADDR_W-1:0] PmpAddr    [PMP_COUNT];
    wire                 SerializeM;
    vm_mode_t SatpMode;                               // Translation controls (csr_file)
    wire  [ASID_W-1:0]     SatpAsid;
    wire  [PPN_W-1:0]      SatpPpn;
    wire                   MStatusSUM, MStatusMXR;
    wire                   TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid; // TLB flush request (csr_file)
    wire  [VPN_W-1:0]      TLBFlushVPN;
    wire  [ASID_W-1:0]     TLBFlushAsid;
    wire                   ITLBMissF, ITLBWaitF, FaultClearI;        // Fetch-side walk handshake
    wire                   PTWBusy;                                  // Walk freezes the pipeline
    wire                   RefillI, FaultI, FaultAccI;               // Walker → ITLB
    wire  [VPN_W-1:0]      RefillVPN;
    wire  [PPN_W-1:0]      RefillPPN;
    wire  [2:0]            RefillLevel;
    wire  [6:0]            RefillFlags;
    wire  [ASID_W-1:0]     RefillAsid;
    logic                  RestartM;
    logic [DATA_WIDTH-1:0] PCBranchSelE;                             // Restart target or branch/jump target
    wire                   TrapIsSet;                                // Trap/MRET redirect this cycle
    wire  [DATA_WIDTH-1:0] CsrOutPC;                                 // Trap vector or mepc

    // ─── riscv_processor: fetch_stage ─────────────────────────────────────────
    fetch_stage #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
        .CACHE_WAY(CACHE_WAY),
        .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .CACHE_READ_ONLY(ICACHE_READ_ONLY),
        .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .PMA_MAP(PMA_MAP),
        .INSTR_W(INSTR_W),
        .TLB_COUNT(TLB_COUNT),
        .PMP_COUNT(PMP_COUNT),
        .PMPADDR_W(PMPADDR_W),
        .ASID_W(ASID_W),
        .VPN_W(VPN_W),
        .VPN_IDX_W(VPN_IDX_W),
        .PPN_W(PPN_W)
    ) 
    Fetch
    (
        .PrivMode(PrivMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .MStatusSUM(MStatusSUM),
        .MStatusMXR(MStatusMXR),
        .TLBFlush(TLBFlush),
        .TLBFlushAnyVA(TLBFlushAnyVA),
        .TLBFlushAnyAsid(TLBFlushAnyAsid),
        .TLBFlushVPN(TLBFlushVPN),
        .TLBFlushAsid(TLBFlushAsid),
        .RefillI(RefillI),
        .RefillVPN(RefillVPN),
        .RefillPPN(RefillPPN),
        .RefillLevel(RefillLevel),
        .RefillFlags(RefillFlags),
        .RefillAsid(RefillAsid),
        .FaultI(FaultI),
        .FaultAccI(FaultAccI),
        .ITLBMissF(ITLBMissF),
        .FaultClearI(FaultClearI),
        .clk(clk),
        .rst(rst),
        .PCF(PCF),
        .FlushD(FlushD),
        .StallD(StallD),
        .FenceIM(FenceIM),
        .CPUInvalidateAll(CPUInvalidateAll),
        .CPUInvalidateDone(CPUInvalidateDone),
        .PCPlus4D(PCPlus4D),
        .InstructionD(InstructionD),
        .ValidD(ValidD),
        .FetchExcD(FetchExcD),
        .FetchExcCauseD(FetchExcCauseD),
        .PCPlus4F(PCPlus4F),
        .CacheHitF(CacheHitF),
        .MAWAddr(IMAWAddr),
        .MAWLen(IMAWLen),
        .MAWSize(IMAWSize),
        .MAWBurst(IMAWBurst),
        .MAWValid(IMAWValid),
        .MAWReady(IMAWReady),
        .MWData(IMWData),
        .MWStrb(IMWStrb),
        .MWLast(IMWLast),
        .MWValid(IMWValid),
        .MWReady(IMWReady),
        .MBReady(IMBReady),
        .MBResp(IMBResp),
        .MBValid(IMBValid),
        .MARAddr(IMARAddr),
        .MARLen(IMARLen),
        .MARSize(IMARSize),
        .MARBurst(IMARBurst),
        .MARValid(IMARValid),
        .MARReady(IMARReady),
        .MRReady(IMRReady),
        .MRRData(IMRRData),
        .MRRResp(IMRRResp),
        .MRRLast(IMRRLast),
        .MRRValid(IMRRValid)
    );

    // ─── riscv_processor: decode_stage ─────────────────────────────────────────
    decode_stage #(.DATA_WIDTH(DATA_WIDTH),.ADDR_WIDTH(ADDR_WIDTH),.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.FLP_WIDTH(FLP_WIDTH),.INSTR_W(INSTR_W),.REG_ADDR_W(REG_ADDR_W)) 
    Decode
    (
        .clk(clk),
        .rst(rst),
        .PCPlus4D(PCPlus4D),
        .InstructionD(InstructionD),
        .ValidD(ValidD),
        .FetchExcD(FetchExcD),
        .FetchExcCauseD(FetchExcCauseD),
        .FetchExcE(FetchExcE),
        .FetchExcCauseE(FetchExcCauseE),
        .FlushE(FlushE),
        .StallE(StallE),
        .RegWriteW(RegWriteW),
        .RdW(RdW),
        .BranchE(BranchE),
        .funct3E(funct3E),
        .ResultW(ResultW),
        .Rs1E(Rs1E),
        .Rs2E(Rs2E),
        .Rs1D(Rs1D),
        .Rs2D(Rs2D),
        .RdE(RdE),
        .ALUControlE(ALUControlE),
        .RD1E(RD1E),
        .RD2E(RD2E),
        .CsrIndexE(CsrIndexE),
        .SignImmE(SignImmE),
        .RegWriteE(RegWriteE),
        .SelectorE(SelectorE),
        .MemWriteE(MemWriteE),
        .MemReadE(MemReadE),
        .PCBranchE(PCBranchE),
        .PCPlus4E(PCPlus4E),
        .ValidE(ValidE),
        .JumpE(JumpE),
        .JalrE(JalrE),
        .CsrOperationE(CsrOperationE),
        .CsrAccessE(CsrAccessE),
        .ALUSrcE(ALUSrcE),
        .AuipcE(AuipcE),
        .WordOpE(WordOpE),
        .AmoE(AmoE),
        .AmoOpE(AmoOpE),
        .MRetE(MRetE),
        .SRetE(SRetE),
        .FenceIE(FenceIE),
        .WfiE(WfiE),
        .SFenceVmaE(SFenceVmaE),
        .EcallE(EcallE),
        .EbreakE(EbreakE),
        .IllegaleInstructionE(IllegaleInstructionE),
        .RdFW(RdFW),
        .FPUOutW(FPUOutW),
        .FPURegWriteW(FPURegWriteW),
        .RdFE(RdFE),
        .RD1FE(RD1FE),
        .RD2FE(RD2FE),
        .FPUControlE(FPUControlE),
        .RoundModeE(RoundModeE),
        .FPURegWriteE(FPURegWriteE),
        .MoveOperationE(MoveOperationE),
        .Rs1FE(Rs1FE),
        .Rs2FE(Rs2FE),
        .FPUValidE(FPUValidE)
    );

    // ─── riscv_processor: execute_stage ───────────────────────────────────────
    execute_stage #(.DATA_WIDTH(DATA_WIDTH),.ADDR_WIDTH(ADDR_WIDTH),.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.STAGES(STAGES),.PRECISION(PRECISION),.PMP_COUNT(PMP_COUNT),.PMPADDR_W(PMPADDR_W),.ASID_W(ASID_W),.PPN_W(PPN_W),.VPN_W(VPN_W)) 
    Execute
    (
        .PrivMode(PrivMode),
        .DataMode(DataMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .SatpPpn(SatpPpn),
        .MStatusSUM(MStatusSUM),
        .MStatusMXR(MStatusMXR),
        .TLBFlush(TLBFlush),
        .TLBFlushAnyVA(TLBFlushAnyVA),
        .TLBFlushAnyAsid(TLBFlushAnyAsid),
        .TLBFlushVPN(TLBFlushVPN),
        .TLBFlushAsid(TLBFlushAsid),
        .SFenceVmaE(SFenceVmaE),
        .clk(clk),
        .rst(rst),
        .ValidE(ValidE),
        .FetchExcE(FetchExcE),
        .FetchExcCauseE(FetchExcCauseE),
        .DataExcM(DataExcM),
        .DataExcCauseM(DataExcCauseM),
        .RD1E(RD1E),
        .RD2E(RD2E),
        .SignImmE(SignImmE),
        .ResultW(ResultW),
        .ALUControlE(ALUControlE),
        .funct3E(funct3E),
        .BranchE(BranchE),
        .PCPlus4E(PCPlus4E),
        .PCBranchE(PCBranchE),
        .PCSrcE(PCSrcE),
        .PCTargetE(PCTargetE),
        .JumpE(JumpE),
        .JalrE(JalrE),
        .AuipcE(AuipcE),
        .WordOpE(WordOpE),
        .AmoE(AmoE),
        .AmoOpE(AmoOpE),
        .ForwardAE(ForwardAE),
        .ForwardBE(ForwardBE),
        .Rs1E(Rs1E),
        .RdE(RdE),
        .ALUSrcE(ALUSrcE),
        .CsrAccessE(CsrAccessE),
        .MRetE(MRetE),
        .SRetE(SRetE),
        .FenceIE(FenceIE),
        .FenceIStartE(FenceIStartE),
        .FenceIM(FenceIM),
        .EcallE(EcallE),
        .EbreakE(EbreakE),
        .ExternalInterrupt(ExternalInterrupt),
        .TimerInterrupt(TimerInterrupt),
        .SoftwareInterrupt(SoftwareInterrupt),
        .SExternalInterrupt(SExternalInterrupt),
        .MTime(MTime),
        .WfiE(WfiE),
        .WfiStallE(WfiStallE),
        .CsrOutPC(CsrOutPC),
        .TrapIsSet(TrapIsSet),
        .TrapTakenM(TrapTakenM),
        .TrapPendingM(TrapPendingM),
        .SerializeM(SerializeM),
        .IllegaleInstructionE(IllegaleInstructionE),
        .CsrOperationE(CsrOperationE),
        .StallE(StallE),
        .StallM(StallM),
        .FlushM(FlushM),
        .ValidM(ValidM),
        .funct3M(funct3M),
        .RegWriteE(RegWriteE),
        .CsrIndexE(CsrIndexE),
        .SelectorE(SelectorE),
        .MemWriteE(MemWriteE),
        .MemReadE(MemReadE),
        .ALUOutM(ALUOutM),
        .WriteDataM(WriteDataM),
        .RdM(RdM),
        .PCPlus4M(PCPlus4M),
        .CsrOutM(CsrOutM),
        .RegWriteM(RegWriteM),
        .SelectorM(SelectorM),
        .MemWriteM(MemWriteM),
        .MemReadM(MemReadM),
        .AmoM(AmoM),
        .AmoOpM(AmoOpM),
        .FPUOutW(FPUOutW),
        .RdFE(RdFE),
        .RD1FE(RD1FE),
        .RD2FE(RD2FE),
        .FPUControlE(FPUControlE),
        .RoundModeE(RoundModeE),
        .MoveOperationE(MoveOperationE),
        .FPURegWriteE(FPURegWriteE),
        .RdFM(RdFM),
        .OverflowM(OverflowM),
        .UnderflowM(UnderflowM),
        .NaNM(NaNM),
        .InfM(InfM),
        .ZeroM(ZeroM),
        .InvalidDivM(InvalidDivM),
        .FPUOutM(FPUOutM),
        .FPURegWriteM(FPURegWriteM),
        .MoveOperationM(MoveOperationM),
        .Rs1FE(Rs1FE),
        .Rs2FE(Rs2FE),
        .ForwardFloatingAE(ForwardFloatingAE),
        .ForwardFloatingBE(ForwardFloatingBE),
        .FPUValidE(FPUValidE),
        .FPUBusyE(FPUBusyE),
        .FPUDoneE(FPUDoneE),
        .DivWaitE(DivWaitE)
    );

    // ─── riscv_processor: memory_stage ─────────────────────────────────────────
    memory_stage #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
        .CACHE_WAY(CACHE_WAY),
        .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .CACHE_READ_ONLY(DCACHE_READ_ONLY),
        .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .FLP_WIDTH(FLP_WIDTH),
        .PMA_MAP(PMA_MAP),
        .TLB_COUNT(TLB_COUNT),
        .PMP_COUNT(PMP_COUNT),
        .PMPADDR_W(PMPADDR_W),
        .ASID_W(ASID_W),
        .VPN_W(VPN_W),
        .VPN_IDX_W(VPN_IDX_W),
        .PPN_W(PPN_W),
        .PTE_OFF_W(PTE_OFF_W)
    ) 
    Memory
    (
        .DataMode(DataMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .SatpPpn(SatpPpn),
        .MStatusSUM(MStatusSUM),
        .MStatusMXR(MStatusMXR),
        .TLBFlush(TLBFlush),
        .TLBFlushAnyVA(TLBFlushAnyVA),
        .TLBFlushAnyAsid(TLBFlushAnyAsid),
        .TLBFlushVPN(TLBFlushVPN),
        .TLBFlushAsid(TLBFlushAsid),
        .ITLBMissF(ITLBMissF),
        .VAddrI(PCF),
        .FaultClearI(FaultClearI),
        .PTWBusy(PTWBusy),
        .ITLBWaitF(ITLBWaitF),
        .RefillI(RefillI),
        .RefillVPN(RefillVPN),
        .RefillPPN(RefillPPN),
        .RefillLevel(RefillLevel),
        .RefillFlags(RefillFlags),
        .RefillAsid(RefillAsid),
        .FaultI(FaultI),
        .FaultAccI(FaultAccI),
        .clk(clk),
        .rst(rst),
        .ValidM(ValidM),
        .ALUOutM(ALUOutM),
        .FenceIM(FenceIM),
        .FenceIBusyM(FenceIBusyM),
        .FenceIRestartM(FenceIRestartM),
        .CPUInvalidateAll(CPUInvalidateAll),
        .CPUInvalidateDone(CPUInvalidateDone),
        .funct3M(funct3M),
        .WriteDataM(WriteDataM),
        .RdM(RdM),
        .CsrOutM(CsrOutM),
        .PCPlus4M(PCPlus4M),
        .RegWriteW(RegWriteW),
        .RegWriteM(RegWriteM),
        .SelectorM(SelectorM),
        .MemWriteM(MemWriteM),
        .MemReadM(MemReadM),
        .AmoM(AmoM),
        .AmoOpM(AmoOpM),
        .StallW(StallW),
        .FlushW(FlushW),
        .TrapPendingM(TrapPendingM),
        .DataExcM(DataExcM),
        .DataExcCauseM(DataExcCauseM),
        .CacheHitM(CacheHitM),
        .ValidW(ValidW),
        .ReadDataW(ReadDataW),
        .RdW(RdW),
        .PCPlus4W(PCPlus4W),
        .SelectorW(SelectorW),
        .CsrOutW(CsrOutW),
        .ALUOutW(ALUOutW),
        .RdFM(RdFM),
        .OverflowM(OverflowM),
        .UnderflowM(UnderflowM),
        .NaNM(NaNM),
        .InfM(InfM),
        .ZeroM(ZeroM),
        .InvalidDivM(InvalidDivM),
        .FPUOutM(FPUOutM),
        .FPURegWriteM(FPURegWriteM),
        .MoveOperationM(MoveOperationM),
        .RdFW(RdFW),
        .OverflowW(OverflowW),
        .UnderflowW(UnderflowW),
        .NaNW(NaNW),
        .InfW(InfW),
        .ZeroW(ZeroW),
        .InvalidDivW(InvalidDivW),
        .FPUOutW(FPUOutW),
        .FPURegWriteW(FPURegWriteW),
        .MoveOperationW(MoveOperationW),
        .MAWAddr(DMAWAddr),
        .MAWLen(DMAWLen),
        .MAWSize(DMAWSize),
        .MAWBurst(DMAWBurst),
        .MAWValid(DMAWValid),
        .MAWReady(DMAWReady),
        .MWData(DMWData),
        .MWStrb(DMWStrb),
        .MWLast(DMWLast),
        .MWValid(DMWValid),
        .MWReady(DMWReady),
        .MBReady(DMBReady),
        .MBResp(DMBResp),
        .MBValid(DMBValid),
        .MARAddr(DMARAddr),
        .MARLen(DMARLen),
        .MARSize(DMARSize),
        .MARBurst(DMARBurst),
        .MARValid(DMARValid),
        .MARReady(DMARReady),
        .MRReady(DMRReady),
        .MRRData(DMRRData),
        .MRRResp(DMRRResp),
        .MRRLast(DMRRLast),
        .MRRValid(DMRRValid)
    );

    always_comb
    begin
        RestartM = FenceIRestartM || SerializeM;
        if (RestartM)
            PCBranchSelE = PCPlus4M;
        else
            PCBranchSelE = PCTargetE;
    end

    // ─── riscv_processor: one AXI4 master ────────────────────────
    // The I-cache is read-only (ICACHE_READ_ONLY): its write channels never
    // become valid, so they are tied off here and never reach the bus.
    logic unused_icache_write;
    always_comb
    begin
        IMAWReady = 1'b0;
        IMWReady  = 1'b0;
        IMBResp   = AXI_OKAY;
        IMBValid  = 1'b0;
        unused_icache_write = ^{IMAWAddr, IMAWLen, IMAWSize, IMAWBurst, IMAWValid,
                                IMWData, IMWStrb, IMWLast, IMWValid, IMBReady};
    end

    axi_arbiter #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) Arbiter
    (
        .clk(clk),
        .rst(rst),
        .IMARAddr(IMARAddr),
        .IMARLen(IMARLen),
        .IMARSize(IMARSize),
        .IMARBurst(IMARBurst),
        .IMARValid(IMARValid),
        .IMARReady(IMARReady),
        .IMRReady(IMRReady),
        .IMRRData(IMRRData),
        .IMRRResp(IMRRResp),
        .IMRRLast(IMRRLast),
        .IMRRValid(IMRRValid),
        .DMAWAddr(DMAWAddr),
        .DMAWLen(DMAWLen),
        .DMAWSize(DMAWSize),
        .DMAWBurst(DMAWBurst),
        .DMAWValid(DMAWValid),
        .DMAWReady(DMAWReady),
        .DMWData(DMWData),
        .DMWStrb(DMWStrb),
        .DMWLast(DMWLast),
        .DMWValid(DMWValid),
        .DMWReady(DMWReady),
        .DMBReady(DMBReady),
        .DMBResp(DMBResp),
        .DMBValid(DMBValid),
        .DMARAddr(DMARAddr),
        .DMARLen(DMARLen),
        .DMARSize(DMARSize),
        .DMARBurst(DMARBurst),
        .DMARValid(DMARValid),
        .DMARReady(DMARReady),
        .DMRReady(DMRReady),
        .DMRRData(DMRRData),
        .DMRRResp(DMRRResp),
        .DMRRLast(DMRRLast),
        .DMRRValid(DMRRValid),
        .MAWAddr(MAWAddr),
        .MAWLen(MAWLen),
        .MAWSize(MAWSize),
        .MAWBurst(MAWBurst),
        .MAWValid(MAWValid),
        .MAWReady(MAWReady),
        .MWData(MWData),
        .MWStrb(MWStrb),
        .MWLast(MWLast),
        .MWValid(MWValid),
        .MWReady(MWReady),
        .MBReady(MBReady),
        .MBResp(MBResp),
        .MBValid(MBValid),
        .MARAddr(MARAddr),
        .MARLen(MARLen),
        .MARSize(MARSize),
        .MARBurst(MARBurst),
        .MARValid(MARValid),
        .MARReady(MARReady),
        .MRReady(MRReady),
        .MRRData(MRRData),
        .MRRResp(MRRResp),
        .MRRLast(MRRLast),
        .MRRValid(MRRValid)
    );

    wb_stage #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .RESET_VECTOR(RESET_VECTOR)) 
    WriteBack
    (
        .clk(clk),
        .rst(rst),
        .PCSrcE(PCSrcE || RestartM),
        .StallF(StallF),
        .PCPlus4W(PCPlus4W),
        .PCPlus4F(PCPlus4F),
        .CsrOutW(CsrOutW),
        .PCBranchE(PCBranchSelE),
        .ALUOutW(ALUOutW),
        .ReadDataW(ReadDataW),
        .CsrOutPC(CsrOutPC),
        .TrapIsSet(TrapIsSet),
        .SelectorW(SelectorW),
        .ResultW(ResultW),
        .PCF(PCF) 
    );

    hazard_unit Hazard
    (
        .Rs1E(Rs1E),
        .Rs2E(Rs2E),
        .RdE(RdE),
        .Rs1D(Rs1D), 
        .Rs2D(Rs2D), 
        .RdM(RdM),
        .RdW(RdW),
        .ICacheHit(CacheHitF),
        .DCacheHit(CacheHitM),
        .FenceIBusyM(FenceIBusyM),
        .PTWBusy(PTWBusy),
        .ITLBWaitF(ITLBWaitF),
        .FenceIFlush(FenceIStartE || FenceIRestartM),
        .RegWriteM(RegWriteM),
        .RegWriteW(RegWriteW),
        .PCSrcE(PCSrcE),
        .TrapIsSet(TrapIsSet),
        .TrapTakenM(TrapTakenM),
        .SerializeM(SerializeM),
        .ForwardAE(ForwardAE),
        .ForwardBE(ForwardBE),
        .StallF(StallF),
        .StallD(StallD),
        .StallE(StallE),
        .StallM(StallM),
        .StallW(StallW),
        .FlushD(FlushD),
        .FlushE(FlushE),
        .FlushM(FlushM),
        .FlushW(FlushW),
        .SelectorE(SelectorE),
        .ForwardFloatingAE(ForwardFloatingAE),
        .ForwardFloatingBE(ForwardFloatingBE),
        .RdFM(RdFM),
        .RdFW(RdFW),
        .Rs1FE(Rs1FE),
        .Rs2FE(Rs2FE),
        .FPURegWriteM(FPURegWriteM),
        .FPURegWriteW(FPURegWriteW),
        .FPUValidE(FPUValidE || DivWaitE),  // A waiting divide holds EX like an FP op
        .FPUDoneE(FPUDoneE),
        .WfiStallE(WfiStallE)
    );

endmodule

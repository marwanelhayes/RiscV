// =============================================================================
// memory_stage.sv
// -----------------------------------------------------------------------------
// Memory stage of the RISC-V 5-stage pipeline.
//
// Responsibilities:
//   - Access data memory for load and store operations
//   - Pass through control signals and data to write-back stage
//   - Handle byte/halfword/word(/doubleword) loads and stores via funct3:
//     store lanes and byte enables, load alignment and sign/zero extension
//   - Access the D-cache only for real loads and stores
//   - Translate the data address through the DTLB in S/U effective mode
//     (MPRV) when satp.MODE != Bare, and check the physical address against
//     PMP and RAM (page fault beats access fault; a non-canonical address is
//     a page fault)
//   - Own the walker shared with the ITLB: while it is busy it owns the
//     D-cache CPU port and the data PMP (PTE reads are S-mode loads of 4 B on
//     RV32, 8 B on RV64); an I
//     walk starts only when MEM holds no memory instruction or FENCE.I
//   - Execute the A extension: LR/SC with a one-entry reservation, and AMO*
//     as a read-modify-write of the D-cache (read, then write, 2+ cycles)
//
// A extension (single in-order hart, blocking cache, so every access is
// atomic and in order; aq/rl need no action):
//   - Reservation: LR sets {ResValid, ResAddr}; SC succeeds iff ResValid and
//     the address equals ResAddr; every SC clears it. Traps and MRET do not
//     clear it (Spike's policy, so the lock-step stays exact; the kernel
//     drops a stale reservation itself with an SC on its trap-return path).
//   - AMO*: the read half holds CacheHitM low for one more cycle so the
//     hazard unit freezes the pipeline while the write half runs.
//   - Uncached (I/O) accesses (Priv §3.6) bypass the cache through uncached_port:
//     one AXI beat, CacheHitM = its Done, a bus error is a precise access fault.
//   - SC and AMO* are not idempotent: once their cache work is done while
//     the pipeline is still frozen (StallW, e.g. by an I-cache miss), the
//     result is latched in AtomicResult and the cache is not touched again.
//
// Instantiates:
//   - cache: L1 data cache (AXI4 master to the data memory)
//   - uncached_port: single-beat AXI4 master for I/O accesses
//   - tlb: data TLB
//   - ptw: Sv32 / Sv39 / Sv48 / Sv57 page-table walker
//   - pmp: data / PTE PMP check
//   - amo_unit: AMO* read-modify-write ALU
// =============================================================================
import shared_pkg::*;

module memory_stage
#(
    parameter int   DATA_WIDTH = 32,                  // XLEN
    parameter int   ADDR_WIDTH = 32,                  // Physical address width
    parameter int   CACHE_TOTAL_LINES  = 32,                          
    parameter int   CACHE_WAY          = 1,                          
    parameter int   CACHE_LINE_WORDS   = 4,                           
    parameter bit   CACHE_READ_ONLY    = 0,                         
    parameter int   CACHE_AXI_SIZE     = 4,
    parameter int   FLP_WIDTH          = FINAL_FLP_WIDTH,  // FLEN
    parameter pma_map_t PMA_MAP        = BENCH_MAP         // Platform memory map (PMA)
) 
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ── MEM/WB register inputs ────────────────────────────────────────────────
    input ValidM,                                   // EX/MEM holds a real instruction
    input TrapPendingM,                             // Suppress side effects of a trapping instruction
    input priv_mode_t DataMode,
    input logic [7:0] PmpCfg [PMP_ENTRIES],
    input logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES],
    output logic DataExcM,                          // Data page or access fault at commit
    output exc_cause_t DataExcCauseM,               // Load/store page or access fault

    // ── Translation (Sv32 / Sv39 / Sv48 / Sv57) ───────────────────────────────
    input vm_mode_t SatpMode,                       // satp.MODE
    input logic [MMU_ASID_W-1:0] SatpAsid,          // satp.ASID
    input logic [MMU_PPN_W-1:0] SatpPpn,            // Root page table
    input logic MStatusSUM,                         // mstatus.SUM
    input logic MStatusMXR,                         // mstatus.MXR
    input logic TLBFlush,                           // SFENCE.VMA or satp MODE change
    input logic TLBFlushAnyVA,                      // ... every address
    input logic TLBFlushAnyAsid,                    // ... every ASID, global pages too
    input logic [MMU_VPN_W-1:0] TLBFlushVPN,         // ... else this page (rs1 >> 12)
    input logic [MMU_ASID_W-1:0] TLBFlushAsid,      // ... else this ASID
    input logic ITLBMissF,                          // Fetch needs a walk
    input logic [DATA_WIDTH-1:0] VAddrI,            // Its address (PCF)
    input logic FaultClearI,                        // Fetch side consumed FaultI
    output logic PTWBusy,                           // Walk in progress or starting: freeze
    output logic ITLBWaitF,                         // ITLB miss waits for MEM to drain
    output logic RefillI,                           // Refill the ITLB
    output logic [MMU_VPN_W-1:0] RefillVPN,
    output logic [MMU_PPN_W-1:0] RefillPPN,
    output logic [2:0] RefillLevel,                 // Page level (0 = 4 KiB)
    output logic [6:0] RefillFlags,                 // {G, D, A, U, X, W, R}
    output logic [MMU_ASID_W-1:0] RefillAsid,       // ASID of the walk
    output logic FaultI,                            // Held fetch-side walk fault
    output logic FaultAccI,                         // ... is an access fault
    input FenceIM,                                  // Instruction-fetch fence in MEM
    input signed [DATA_WIDTH-1:0] ALUOutM,          // Address computed by ALU
    input signed [DATA_WIDTH-1:0] WriteDataM,       // Data to store
    input [DATA_WIDTH-1:0] PCPlus4M,                // PC+4 from execute
    input gpr_t RdM,                                // Destination register
    input logic [2:0] funct3M,                      // Load/store size select
    input RegWriteM,                               // Register write enable
    input logic [DATA_WIDTH-1:0] CsrOutM,          // CSR read data
    input selector_t SelectorM,                    // Write-back data select
    input MemWriteM,                               // Memory write enable
    input MemReadM,                                // Memory read enable
    input AmoM,                                    // A extension instruction
    input amo_op_t AmoOpM,                         // A extension operation

    // ── Pipeline control from hazard unit ────────────────────────────────────
    input FlushW,                                  // Bubble into MEM/WB
    input StallW,                                  // Hold MEM/WB

    // ── Instruction-cache maintenance ────────────────────────────────────────
    input CPUInvalidateDone,
    output logic CPUInvalidateAll,
    output logic FenceIBusyM,                       // Hold the fence in MEM
    output logic FenceIRestartM,                    // Restart fetch at PCPlus4M

    // ── FPU inputs from execute stage ─────────────────────────────────────────
    input fpr_t RdFM,                               // FPR destination
    input logic OverflowM,                         // FPU overflow flag
    input logic UnderflowM,                        // FPU underflow flag
    input logic NaNM,                              // FPU NaN flag
    input logic InfM,                              // FPU infinity flag
    input logic ZeroM,                             // FPU zero flag
    input logic InvalidDivM,                       // Invalid division flag
    input logic [FLP_WIDTH-1:0] FPUOutM,           // FPU result
    input move_operation_t MoveOperationM,         // FPU move operation
    input FPURegWriteM,                             // FPR write enable

    // ── Outputs to write-back stage ───────────────────────────────────────────
    output logic ValidW,                                // MEM/WB holds a real instruction
    output logic signed [DATA_WIDTH-1:0] ReadDataW,    // Loaded data
    output gpr_t RdW,                                   // Destination register
    output logic RegWriteW,                             // Register write enable
    output selector_t SelectorW,                        // Write-back select
    output logic [DATA_WIDTH-1:0] PCPlus4W,             // PC+4 to WB
    output logic [DATA_WIDTH-1:0] CsrOutW,             // CSR data to WB
    output logic signed [DATA_WIDTH-1:0] ALUOutW,     // ALU result to WB

    // ── FPU outputs to write-back stage ───────────────────────────────────────
    output fpr_t RdFW,                                  // FPR destination
    output logic OverflowW,                            // FPU overflow flag
    output logic UnderflowW,                            // FPU underflow flag
    output logic NaNW,                                 // FPU NaN flag
    output logic InfW,                                 // FPU infinity flag
    output logic ZeroW,                                // FPU zero flag
    output logic InvalidDivW,                           // Invalid division flag
    output logic [FLP_WIDTH-1:0] FPUOutW,             // FPU result
    output move_operation_t MoveOperationW,            // FPU move operation
    output logic FPURegWriteW,                          // FPR write enable

    // ── AXI4 master interface: write address channel ─────────────────────────
    output logic [ADDR_WIDTH-1:0] MAWAddr,
    output logic [7:0]            MAWLen,
    output logic [CACHE_AXI_SIZE-1:0]   MAWSize,
    output axi_burst_t            MAWBurst,
    output logic                  MAWValid,
    input  logic                  MAWReady,

    // ── AXI4 master interface: write data channel ────────────────────────────
    output logic [DATA_WIDTH-1:0] MWData,
    output logic [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                  MWLast,
    output logic                  MWValid,
    input  logic                  MWReady,

    // ── AXI4 master interface: write response channel ────────────────────────
    output logic                  MBReady,
    input  axi_resp_t             MBResp,
    input  logic                  MBValid,

    // ── AXI4 master interface: read address channel ──────────────────────────
    output logic [ADDR_WIDTH-1:0] MARAddr,
    output logic [7:0]            MARLen,
    output logic [CACHE_AXI_SIZE-1:0]   MARSize,
    output axi_burst_t            MARBurst,
    output logic                  MARValid,
    input  logic                  MARReady,

    // ── AXI4 master interface: read data channel ─────────────────────────────
    output logic                  MRReady,
    input  logic [DATA_WIDTH-1:0] MRRData,
    input  axi_resp_t             MRRResp,
    input  logic                  MRRLast,
    input  logic                  MRRValid,

    // ── Cache Response Signals ─────────────────────────
    output logic                 CacheHitM                     // Cache hit signal for stalling logic
);

    localparam int DATA_BYTES = DATA_WIDTH / 8;
    localparam int BYTE_OFF_W = $clog2(DATA_BYTES);
    localparam int PA_W = (DATA_WIDTH == 64) ? 64 : 34;     // Bare keeps the full XLEN address on RV64

    // ─── Internal wires – data memory interface ──────────────────────────────
    logic [DATA_WIDTH-1:0] ReadDataM;           // Word returned by the cache
    logic [DATA_WIDTH-1:0] LoadDataM;           // Aligned, extended load value
    logic [DATA_WIDTH-1:0] StoreDataM;          // Store data replicated over the lanes
    logic [DATA_BYTES-1:0] ByteEnM;             // Store byte enables
    logic [BYTE_OFF_W-1:0] ByteOffsetM;         // Byte offset inside the word
    logic [DATA_WIDTH-1:0] ShiftedM;            // Loaded word shifted down to byte 0

    // ─── Internal wires – A extension ────────────────────────────────────────
    logic AccessM;                              // M instruction may access memory
    logic AccessOkM;                            // ... translated, and PMP/RAM checks passed
    logic DataPmpAllow;
    logic DataPmaExists, DataPmaCacheable, DataPmaWritable, DataPmaAmoOk;   // PMA of the M access / PTE read
    logic DataPmaExecutable;
    logic unused_data_pma;                      // data side never executes
    logic DataPmaFaultM;                        // M access breaks a PMA rule

    // ─── Internal wires – translation ────────────────────────────────────────
    logic MemAccM;                              // Real load/store/AMO that may access memory
    logic TranslateM;                           // ALUOutM is a virtual address
    logic DTLBHit, DTLBPageFault, DTLBVAFault, DTLBMissM;
    logic [MMU_PA_W-1:0] DTLBPAddr;
    logic [PA_W-1:0] PAddrM;                    // Physical data address
    logic DataPageM;                            // Data page fault
    logic PtwFreeM;                             // No memory instruction or FENCE.I in MEM
    logic PtwReadEn, PtwAddrFault;
    logic [MMU_PA_W-1:0] PtwAddr;
    logic RefillD, FaultD, FaultAccD;
    logic IsLrM, IsScM, IsRmwM;                 // Which atomic is in MEM
    logic ScOkM;                                // SC holds a matching reservation
    logic CacheReadEnM, CacheWriteEnM;          // D-cache access of this cycle
    logic CacheHitC;                            // Raw D-cache hit
    logic [DATA_WIDTH-1:0] CacheDataC;          // Word returned by the D-cache
    logic UncachedM;                            // M access goes to the uncached port
    logic UcReq, UcBusy, UcDone, UcErr;         // Uncached port handshake with MEM
    logic CacheAxiBusy, CRdOut, CWrOut;         // D-cache AXI transfer pending / in flight
    logic [DATA_WIDTH-1:0] UcRData;             // Uncached load word (bus byte lanes)
    logic [2:0] UcSizeM;                        // log2(access bytes)
    logic RmwReadDoneM;                         // AMO* read half completes
    logic AtomicDoneNowM;                       // SC / AMO* write completes
    logic [DATA_WIDTH-1:0] AmoNewM;             // Value an AMO* writes
    logic [DATA_WIDTH-1:0] StoreSrcM;           // Store data before lane replication
    logic [DATA_WIDTH-1:0] ResultDataM;         // Value loaded into ReadDataW
    logic ResValid;                             // Reservation valid
    logic [PA_W-1:0] ResAddr;                   // Reserved physical address
    logic AmoWritePhase;                        // AMO* read half done, write next
    logic AtomicDone;                           // SC / AMO* done, waiting for MEM/WB
    logic [DATA_WIDTH-1:0] AtomicResult;        // AMO* old value / SC status

    logic [ADDR_WIDTH-1:0] CAWAddr, UAWAddr, CARAddr, UARAddr;
    logic [7:0] CAWLen, UAWLen, CARLen, UARLen;
    logic [CACHE_AXI_SIZE-1:0] CAWSize, UAWSize, CARSize, UARSize;
    axi_burst_t CAWBurst, UAWBurst, CARBurst, UARBurst;
    logic CAWValid, UAWValid, CARValid, UARValid;
    logic [DATA_WIDTH-1:0] CWData, UWData;
    logic [(DATA_WIDTH/8)-1:0] CWStrb, UWStrb;
    logic CWLast, UWLast, CWValid, UWValid;
    logic CBReady, UBReady, CRReady, URReady;

    fence_state_t FenceState;
    logic CPUFlushAll, CPUFlushDone;

    // ─── Data translation (DTLB) ──────────────────────────────────────────────
    tlb #(.DATA_WIDTH(DATA_WIDTH), .ENTRIES(TLB_ENTRIES)) DTLB
    (
        .clk(clk),
        .rst(rst),
        .VAddr(ALUOutM),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .IsFetch(1'b0),
        .IsStore(MemWriteM),
        .Mode(DataMode),
        .Sum(MStatusSUM),
        .Mxr(MStatusMXR),
        .TLBHit(DTLBHit),
        .PAddr(DTLBPAddr),
        .PageFault(DTLBPageFault),
        .VAFault(DTLBVAFault),
        .RefillEn(RefillD),
        .RefillVPN(RefillVPN),
        .RefillPPN(RefillPPN),
        .RefillLevel(RefillLevel),
        .RefillFlags(RefillFlags),
        .RefillAsid(RefillAsid),
        .FlushEn(TLBFlush),
        .FlushAnyVA(TLBFlushAnyVA),
        .FlushAnyAsid(TLBFlushAnyAsid),
        .FlushVPN(TLBFlushVPN),
        .FlushAsid(TLBFlushAsid)
    );

    assign AccessM    = !TrapPendingM;
    assign MemAccM    = ValidM && (MemReadM || MemWriteM) && AccessM;
    assign TranslateM = (SatpMode != Bare) && (DataMode != MachineMode);
    assign PAddrM     = TranslateM ? PA_W'(DTLBPAddr) : PA_W'($unsigned(ALUOutM));
    assign DTLBMissM  = MemAccM && TranslateM && !DTLBHit && !DTLBVAFault && !FaultD;
    assign PtwFreeM   = !(ValidM && (MemReadM || MemWriteM || FenceIM));
    assign ITLBWaitF  = ITLBMissF && !PtwFreeM;

    // ─── Page-table walker (owns the D-cache port and the PMP while busy) ────
    ptw #(.DATA_WIDTH(DATA_WIDTH)) PTW
    (
        .clk(clk),
        .rst(rst),
        .ReqI(ITLBMissF && PtwFreeM),
        .ReqD(DTLBMissM),
        .VAddrI(VAddrI),
        .VAddrD(ALUOutM),
        .SatpMode(SatpMode),
        .SatpPpn(SatpPpn),
        .SatpAsid(SatpAsid),
        .PtwReadEn(PtwReadEn),
        .PtwAddr(PtwAddr),
        .PtwAddrFault(PtwAddrFault),
        .PtwReadDone(CacheHitC),
        .PtwReadData(ReadDataM),                   // Whole PTE: 4 B on RV32, 8 B on RV64
        .RefillI(RefillI),
        .RefillD(RefillD),
        .RefillVPN(RefillVPN),
        .RefillPPN(RefillPPN),
        .RefillLevel(RefillLevel),
        .RefillFlags(RefillFlags),
        .RefillAsid(RefillAsid),
        .FaultI(FaultI),
        .FaultAccI(FaultAccI),
        .FaultD(FaultD),
        .FaultAccD(FaultAccD),
        .FaultClearI(FaultClearI),
        .FaultClearD(!StallW),                     // StallW = StallM: the M instruction commits
        .PTWBusy(PTWBusy)
    );

    // ─── Data PMP: the M access, or a PTE read (S-mode load of the PTE size) ─
    pmp #(.DATA_WIDTH(DATA_WIDTH), .ENTRIES(PMP_ENTRIES)) DataPmp
    (
        .PAddr(PTWBusy ? PMP_PA_W'(PtwAddr) : PMP_PA_W'(PAddrM)),
        .Double(PTWBusy ? (DATA_WIDTH == 64) : (load_store_t'(funct3M) == D)),   // RV64 PTE: 8 B (Priv §12.4)
        .IsFetch(1'b0),
        .IsStore(!PTWBusy && MemWriteM),
        .Mode(PTWBusy ? SupervisorMode : DataMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .Allow(DataPmpAllow)
    );

    // ─── Data PMA: same address as the PMP (Priv §3.6) ───────────────────────
    pma #(.PA_W(PA_W), .MAP(PMA_MAP)) DataPma
    (
        .PAddr(PTWBusy ? PA_W'(PtwAddr) : PAddrM),
        .Exists(DataPmaExists),
        .Cacheable(DataPmaCacheable),
        .Executable(DataPmaExecutable),
        .Writable(DataPmaWritable),
        .AmoOk(DataPmaAmoOk)
    );
    assign unused_data_pma = DataPmaExecutable;
    // A PTE lives in cacheable main memory (Ssccptr); Cacheable implies Exists
    assign PtwAddrFault  = !DataPmpAllow || !DataPmaCacheable;
    // Missing region, store to the ROM, or LR/SC/AMO outside main memory (Priv §3.6.3.1-2):
    // AMO* and SC carry MemWriteM, so the cause below is a store access fault; LR is a load
    assign DataPmaFaultM = !DataPmaExists || (MemWriteM && !DataPmaWritable) || (AmoM && !DataPmaAmoOk);

    // A non-canonical address, a walk fault or a page fault beats the PMP/PMA check of
    // the final address (Priv §12.4 / §12.3.2; Spike mmu.cc:736-741 checks the VA before the walk)
    assign DataPageM     = MemAccM && ((TranslateM && DTLBVAFault) || (TranslateM && DTLBHit && DTLBPageFault) ||
                                       (FaultD && !FaultAccD));
    // UcDone && UcErr: the bus answered this M instruction with an error (precise access fault).
    // UcErr is a register, so DataExcM -> AccessOkM -> UncachedM is not a loop.
    assign DataExcM      = DataPageM || (UcDone && UcErr) ||
                           (MemAccM && ((FaultD && FaultAccD) ||
                                        ((!TranslateM || DTLBHit) && (!DataPmpAllow || DataPmaFaultM))));
    assign DataExcCauseM = MemWriteM ? (DataPageM ? StorePageFault : StoreAccessFault)
                                     : (DataPageM ? LoadPageFault : LoadAccessFault);
    assign AccessOkM     = AccessM && !DataExcM && !DTLBMissM;

    // ─── Uncached (I/O) access: a PTE read is cacheable by construction (PtwAddrFault) ──
    assign UncachedM = AccessOkM && (MemReadM || MemWriteM) && !PTWBusy && !DataPmaCacheable;
    // The cache can finish a refill burst after its CacheHit (read-through): the uncached
    // port starts only when the cache has no AXI transfer pending or in flight.
    assign CacheAxiBusy = CARValid || CAWValid || CWValid || CRdOut || CWrOut;
    assign UcReq        = UncachedM && !UcBusy && !CacheAxiBusy;
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            CRdOut <= 1'b0;
            CWrOut <= 1'b0;
        end
        else
        begin
            if (CARValid && MARReady)
                CRdOut <= 1'b1;
            else if (CRReady && MRRValid && MRRLast)
                CRdOut <= 1'b0;
            if (CAWValid && MAWReady)
                CWrOut <= 1'b1;
            else if (CBReady && MBValid)
                CWrOut <= 1'b0;
        end
    end
    assign ReadDataM = UncachedM ? UcRData : CacheDataC;
    always_comb
    begin
        case (load_store_t'(funct3M))
            B, BU:   UcSizeM = 3'd0;
            HW, HWU: UcSizeM = 3'd1;
            W, WU:   UcSizeM = 3'd2;
            default: UcSizeM = 3'(BYTE_OFF_W);
        endcase
    end

    // ─── FENCE.I: write back data before invalidating instructions ────────────
    assign CPUFlushAll = AccessM && ValidM && FenceIM && (FenceState == FENCE_IDLE);
    assign CPUInvalidateAll = (FenceState == FENCE_FLUSH) && CPUFlushDone;
    assign FenceIRestartM = (FenceState == FENCE_INVALIDATE) && CPUInvalidateDone;
    assign FenceIBusyM = AccessM && ValidM && FenceIM && !FenceIRestartM;

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
            FenceState <= FENCE_IDLE;
        else
        begin
            case (FenceState)
                FENCE_IDLE:       if (CPUFlushAll)       FenceState <= FENCE_FLUSH;
                FENCE_FLUSH:      if (CPUInvalidateAll)   FenceState <= FENCE_INVALIDATE;
                FENCE_INVALIDATE: if (FenceIRestartM)    FenceState <= FENCE_IDLE;
                default:                                 FenceState <= FENCE_IDLE;
            endcase
        end
    end

    // ─── Load alignment and sign/zero extension ──────────────────────────────
    always_comb
    begin
        ByteOffsetM = ALUOutM[BYTE_OFF_W-1:0];
        ShiftedM = ReadDataM >> (8 * ByteOffsetM);
        case(load_store_t'(funct3M))
            B:       LoadDataM = DATA_WIDTH'(signed'(ShiftedM[7:0]));
            HW:      LoadDataM = DATA_WIDTH'(signed'(ShiftedM[15:0]));
            W:       LoadDataM = DATA_WIDTH'(signed'(ShiftedM[31:0]));
            BU:      LoadDataM = DATA_WIDTH'(ShiftedM[7:0]);
            HWU:     LoadDataM = DATA_WIDTH'(ShiftedM[15:0]);
            WU:      LoadDataM = DATA_WIDTH'(ShiftedM[31:0]);
            default: LoadDataM = ShiftedM;                  // LD (RV64)
        endcase
    end

    // ─── Store lane replication and byte enables ─────────────────────────────
    always_comb
    begin
        StoreDataM = StoreSrcM;
        ByteEnM = '1;
        case(load_store_t'(funct3M))
            B:       begin
                        StoreDataM = {DATA_BYTES{StoreSrcM[7:0]}};
                        ByteEnM = DATA_BYTES'(1) << ByteOffsetM;
                     end
            HW:      begin
                        StoreDataM = {(DATA_BYTES/2){StoreSrcM[15:0]}};
                        ByteEnM = DATA_BYTES'(2'b11) << ByteOffsetM;
                     end
            W:       begin
                        StoreDataM = {(DATA_BYTES/4){StoreSrcM[31:0]}};
                        ByteEnM = DATA_BYTES'(4'b1111) << ByteOffsetM;
                     end
            default: begin                                  // SD (RV64)
                        StoreDataM = StoreSrcM;
                        ByteEnM = '1;
                     end
        endcase
    end

    // ─── A extension: access control ─────────────────────────────────────────
    always_comb
    begin
        IsLrM = AccessOkM && AmoM && (AmoOpM == AMO_LR); // Load-Reserved instruction
        IsScM = AccessOkM && AmoM && (AmoOpM == AMO_SC); // Store-Conditional instruction
        IsRmwM = AccessOkM && AmoM && !IsLrM && !IsScM; // Read-Modify-Write AMO* instruction
        ScOkM = ResValid && (ResAddr == PAddrM);                  // Spike reserves the PA

        // AMO* reads first, then writes; a failed SC does not write; nothing
        // touches the cache again once an SC / AMO* is done.
        CacheReadEnM = AccessOkM && MemReadM && !UncachedM && !AtomicDone && !(IsRmwM && AmoWritePhase);
        CacheWriteEnM = AccessOkM && MemWriteM && !UncachedM && !AtomicDone &&
                        (IsRmwM ? AmoWritePhase : (!IsScM || ScOkM));

        RmwReadDoneM = IsRmwM && !AtomicDone && !AmoWritePhase && CacheHitC;
        AtomicDoneNowM = (IsScM || (IsRmwM && AmoWritePhase)) && !AtomicDone && CacheHitC;

        // The read half of an AMO* is never the last cycle in MEM
        CacheHitM = UncachedM ? UcDone : (CacheHitC && !(IsRmwM && !AmoWritePhase && !AtomicDone));

        StoreSrcM = IsRmwM ? AmoNewM : WriteDataM;

        if(IsRmwM || AtomicDone)
            ResultDataM = AtomicResult;
        else if(IsScM)
            ResultDataM = DATA_WIDTH'(!ScOkM);         // 0 = success, 1 = failure
        else
            ResultDataM = LoadDataM;
    end

    // ─── A extension: reservation and RMW sequencing ─────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ResValid <= 1'b0;
            ResAddr <= '0;
            AmoWritePhase <= 1'b0;
            AtomicDone <= 1'b0;
            AtomicResult <= '0;
        end
        else
        begin
            if (RmwReadDoneM)
            begin
                AmoWritePhase <= 1'b1;
                AtomicResult <= LoadDataM;             // Old value = rd result
            end

            if (AtomicDoneNowM)
            begin
                AmoWritePhase <= 1'b0;
                AtomicDone <= StallW;                  // Frozen: keep the result
                if (IsScM)
                    AtomicResult <= DATA_WIDTH'(!ScOkM);
            end
            else if (!StallW)
            begin
                AtomicDone <= 1'b0;
            end

            if (IsLrM && CacheHitC)
            begin
                ResValid <= 1'b1;
                ResAddr <= PAddrM;
            end
            else if (IsScM && AtomicDoneNowM)
            begin
                ResValid <= 1'b0;
            end
        end
    end

    // ─── amo_unit: AMO* read-modify-write ALU ────────────────────────────────
    amo_unit #(.DATA_WIDTH(DATA_WIDTH)) AmoUnit
    (
        .AmoOp(AmoOpM),
        .IsWord(load_store_t'(funct3M) == W),
        .OldData(AtomicResult),
        .SrcData(WriteDataM),
        .NewData(AmoNewM)
    );

    cache #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .TOTAL_LINES(CACHE_TOTAL_LINES),
        .WAY(CACHE_WAY),
        .LINE_WORDS(CACHE_LINE_WORDS),
        .READ_ONLY(CACHE_READ_ONLY),
        .AXI_SIZE(CACHE_AXI_SIZE)
    ) DCache (
                    
        .clk(clk),
        .rst(rst),
        .CPUAddr(PTWBusy ? PtwAddr[ADDR_WIDTH-1:0] : PAddrM[ADDR_WIDTH-1:0]),
        .CPUWriteData(StoreDataM),
        .CPUByteEn(ByteEnM),
        .CPUWriteEn(CacheWriteEnM),
        .CPUReadEn(PTWBusy ? PtwReadEn : CacheReadEnM),
        .CPUFlushAll(CPUFlushAll),
        .CPUFlushDone(CPUFlushDone),
        .CPUInvalidateAll(1'b0),
        .CPUInvalidateDone(),
        .CPUReadData(CacheDataC),
        .CacheHit(CacheHitC),    
        .MAWAddr(CAWAddr),
        .MAWLen(CAWLen),
        .MAWSize(CAWSize),
        .MAWBurst(CAWBurst),
        .MAWValid(CAWValid),
        .MAWReady(MAWReady),
        .MWData(CWData),
        .MWStrb(CWStrb),
        .MWLast(CWLast),
        .MWValid(CWValid),
        .MWReady(MWReady),
        .MBReady(CBReady),
        .MBResp(MBResp),
        .MBValid(MBValid),
        .MARAddr(CARAddr),
        .MARLen(CARLen),
        .MARSize(CARSize),
        .MARBurst(CARBurst),
        .MARValid(CARValid),
        .MARReady(MARReady),
        .MRReady(CRReady),
        .MRRData(MRRData),
        .MRRResp(MRRResp),
        .MRRLast(MRRLast),
        .MRRValid(MRRValid)    
        );

    // ─── Uncached port: owns the D AXI master while it is busy (the cache is idle then) ──
    uncached_port #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE)
    ) UcPort (
        .clk(clk),
        .rst(rst),
        .Req(UcReq),
        .IsWrite(MemWriteM),
        .Addr(PAddrM[ADDR_WIDTH-1:0]),
        .Size(UcSizeM),
        .WData(StoreDataM),
        .ByteEn(ByteEnM),
        .StallW(StallW),
        .Busy(UcBusy),
        .Done(UcDone),
        .RData(UcRData),
        .Err(UcErr),
        .MAWAddr(UAWAddr),
        .MAWLen(UAWLen),
        .MAWSize(UAWSize),
        .MAWBurst(UAWBurst),
        .MAWValid(UAWValid),
        .MAWReady(MAWReady),
        .MWData(UWData),
        .MWStrb(UWStrb),
        .MWLast(UWLast),
        .MWValid(UWValid),
        .MWReady(MWReady),
        .MBReady(UBReady),
        .MBResp(MBResp),
        .MBValid(MBValid),
        .MARAddr(UARAddr),
        .MARLen(UARLen),
        .MARSize(UARSize),
        .MARBurst(UARBurst),
        .MARValid(UARValid),
        .MARReady(MARReady),
        .MRReady(URReady),
        .MRRData(MRRData),
        .MRRResp(MRRResp),
        .MRRLast(MRRLast),
        .MRRValid(MRRValid)
    );

    assign MAWAddr  = UcBusy ? UAWAddr  : CAWAddr;
    assign MAWLen   = UcBusy ? UAWLen   : CAWLen;
    assign MAWSize  = UcBusy ? UAWSize  : CAWSize;
    assign MAWBurst = UcBusy ? UAWBurst : CAWBurst;
    assign MAWValid = UcBusy ? UAWValid : CAWValid;
    assign MWData   = UcBusy ? UWData   : CWData;
    assign MWStrb   = UcBusy ? UWStrb   : CWStrb;
    assign MWLast   = UcBusy ? UWLast   : CWLast;
    assign MWValid  = UcBusy ? UWValid  : CWValid;
    assign MBReady  = UcBusy ? UBReady  : CBReady;
    assign MARAddr  = UcBusy ? UARAddr  : CARAddr;
    assign MARLen   = UcBusy ? UARLen   : CARLen;
    assign MARSize  = UcBusy ? UARSize  : CARSize;
    assign MARBurst = UcBusy ? UARBurst : CARBurst;
    assign MARValid = UcBusy ? UARValid : CARValid;
    assign MRReady  = UcBusy ? URReady  : CRReady;

    // ─── MEM/WB pipeline register ─────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ValidW <= 1'b0;
            ReadDataW <= '0;
            RegWriteW <= 1'b0;
            SelectorW <= ALUToReg;
            RdW <= zero;
            ALUOutW <= '0;
            PCPlus4W <= '0;
            CsrOutW <= '0;
            RdFW <= f0;
            OverflowW <= 1'b0;
            UnderflowW <= 1'b0;
            NaNW <= 1'b0;
            InfW <= 1'b0;
            ZeroW <= 1'b0;
            InvalidDivW <= 1'b0;
            FPUOutW <= '0;
            MoveOperationW <= FPUToFPU;
            FPURegWriteW <= 1'b0;
        end
        else if (FlushW)
        begin
            ValidW <= 1'b0;
            ReadDataW <= '0;
            RegWriteW <= 1'b0;
            SelectorW <= ALUToReg;
            RdW <= zero;
            ALUOutW <= '0;
            PCPlus4W <= '0;
            CsrOutW <= '0;
            RdFW <= f0;
            OverflowW <= 1'b0;
            UnderflowW <= 1'b0;
            NaNW <= 1'b0;
            InfW <= 1'b0;
            ZeroW <= 1'b0;
            InvalidDivW <= 1'b0;
            FPUOutW <= '0;
            MoveOperationW <= FPUToFPU;
            FPURegWriteW <= 1'b0;
        end
        else if (!StallW)
        begin
            ValidW <= ValidM;
            ReadDataW <= ResultDataM;
            RegWriteW <= RegWriteM;
            SelectorW <= SelectorM;
            RdW <= RdM;
            PCPlus4W <= PCPlus4M;
            ALUOutW <= ALUOutM;
            CsrOutW <= CsrOutM;
            RdFW <= RdFM;
            OverflowW <= OverflowM;
            UnderflowW <= UnderflowM;
            NaNW <= NaNM;
            InfW <= InfM;
            ZeroW <= ZeroM;
            InvalidDivW <= InvalidDivM;
            FPUOutW <= FPUOutM;
            MoveOperationW <= MoveOperationM;
            FPURegWriteW <= FPURegWriteM;
        end
    end
    
endmodule

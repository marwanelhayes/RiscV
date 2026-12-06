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
//   - Misaligned loads and stores in main memory (Unpriv §2.6, Zicclsm): an
//     access that crosses a cache word is split into two word accesses
//     (MisLo, MisHi); a store first only checks its low part, then writes the
//     high part, then the low part (MisLoWr), so nothing is written unless
//     both parts pass. PMP/PMA check each part (Priv §3.7.1.3, §12.3.1); a
//     fault on the high part reports its first byte in tval (Priv §3.1.16).
//     A misaligned access to I/O is an access fault (no splitting on the bus)
//
// A extension (single in-order hart, blocking cache, so every access is
// atomic and in order; aq/rl need no action):
//   - Reservation: LR sets {ResValid, ResAddr}; SC succeeds iff ResValid and
//     the address equals ResAddr; every SC clears it. Traps and MRET do not
//     clear it (the kernel drops a stale reservation itself with an SC on its
//     trap-return path).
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
    parameter int   DATA_WIDTH = 32,   // XLEN
    parameter int   ADDR_WIDTH = 32,   // Physical address width
    parameter int   CACHE_TOTAL_LINES  = 32,
    parameter int   CACHE_WAY          = 1,
    parameter int   CACHE_LINE_WORDS   = 4,
    parameter bit   CACHE_READ_ONLY    = 0,
    parameter int   CACHE_AXI_SIZE     = 4,
    parameter int   FLP_WIDTH          = 32,   // FLEN
    parameter pma_map_t PMA_MAP        = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                           IoBase: 64'h0, IoLimit: 64'h0},   // Platform memory map (PMA)
    parameter int   TLB_COUNT          = 8,   // DTLB entries
    parameter int   PMP_COUNT          = 16,   // PMP entries
    parameter int   PMPADDR_W          = 32,   // pmpaddr width: 32 / 54
    parameter int   ASID_W             = 9,   // ASIDMAX: 9 / 16
    parameter int   VPN_W              = 20,   // widest VPN: 20 / 45
    parameter int   VPN_IDX_W          = 10,   // VPN bits per level: 10 / 9
    parameter int   PPN_W              = 22,   // PTE PPN bits: 22 / 44
    parameter int   PTE_OFF_W          = 2   // log2 of the PTE size in bytes: 2 / 3
) 
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ── MEM/WB register inputs ────────────────────────────────────────────────
    input ValidM,                                   // EX/MEM holds a real instruction
    input TrapPendingM,                             // Suppress side effects of a trapping instruction
    input priv_mode_t DataMode,
    input logic [7:0] PmpCfg [PMP_COUNT],
    input logic [PMPADDR_W-1:0] PmpAddr [PMP_COUNT],
    output logic DataExcM,                          // Data page or access fault at commit
    output exc_cause_t DataExcCauseM,               // Load/store page or access fault
    output logic [DATA_WIDTH-1:0] DataTvalM,        // Its faulting address (the part that faulted)

    // ── Translation (Sv32 / Sv39 / Sv48 / Sv57) ───────────────────────────────
    input vm_mode_t SatpMode,                       // satp.MODE
    input logic [ASID_W-1:0] SatpAsid,          // satp.ASID
    input logic [PPN_W-1:0] SatpPpn,            // Root page table
    input logic MStatusSUM,                         // mstatus.SUM
    input logic MStatusMXR,                         // mstatus.MXR
    input logic TLBFlush,                           // SFENCE.VMA or satp MODE change
    input logic TLBFlushAnyVA,                      // ... every address
    input logic TLBFlushAnyAsid,                    // ... every ASID, global pages too
    input logic [VPN_W-1:0] TLBFlushVPN,         // ... else this page (rs1 >> 12)
    input logic [ASID_W-1:0] TLBFlushAsid,      // ... else this ASID
    input logic ITLBMissF,                          // Fetch needs a walk
    input logic [DATA_WIDTH-1:0] VAddrI,            // Its address (PCF)
    input logic FaultClearI,                        // Fetch side consumed FaultI
    output logic PTWBusy,                           // Walk in progress or starting: freeze
    output logic ITLBWaitF,                         // ITLB miss waits for MEM to drain
    output logic RefillI,                           // Refill the ITLB
    output logic [VPN_W-1:0] RefillVPN,
    output logic [PPN_W-1:0] RefillPPN,
    output logic [2:0] RefillLevel,                 // Page level (0 = 4 KiB)
    output logic [6:0] RefillFlags,                 // {G, D, A, U, X, W, R}
    output logic [ASID_W-1:0] RefillAsid,       // ASID of the walk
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
    input logic [FLP_WIDTH-1:0] FPUOutM,           // FPU result
    input move_operation_t MoveOperationM,         // FPU move operation
    input FPURegWriteM,                             // FPR write enable
    input FpLoadM,                                  // FLW: the loaded word is the FPR result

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

    localparam int  PA_W               = (DATA_WIDTH == 64) ? 64 : 34;   // Bare keeps the full XLEN address on RV64
    localparam int  TLB_PA_W           = PPN_W + 12;   // translated PA: 34 / 56
    localparam int  PMPPA_W            = PMPADDR_W + 2;   // PMP physical address width: 34 / 56
    localparam int DATA_BYTES = DATA_WIDTH / 8;
    localparam int BYTE_OFF_W = $clog2(DATA_BYTES);
    localparam int PAGE_OFF_W = 12;              // 4 KiB pages (Priv §12.3)

    // ─── Internal wires – data memory interface ──────────────────────────────
    logic [DATA_WIDTH-1:0] ReadDataM;           // Word returned by the cache
    logic [DATA_WIDTH-1:0] LoadDataM;           // Aligned, extended load value
    logic [DATA_WIDTH-1:0] StoreDataM;          // Store data replicated over the lanes
    logic [DATA_BYTES-1:0] ByteEnM;             // Store byte enables
    logic [BYTE_OFF_W-1:0] ByteOffsetM;         // Byte offset inside the word
    logic [DATA_WIDTH-1:0] ShiftedM;            // Loaded word shifted down to byte 0

    // ─── Internal wires – misaligned split ───────────────────────────────────
    logic [3:0] SizeM;                          // Access size in bytes: 1 / 2 / 4 / 8
    logic [7:0] SizeMaskM;                      // Byte mask of the access at offset 0
    logic [PAGE_OFF_W-1:0] PageOffM;            // Byte offset inside the page
    logic MisalignedM;                          // Not naturally aligned
    logic CrossWordM;                           // Needs two cache-word accesses
    logic CrossPageM;                           // ... and the high part lies in the next page
    logic [DATA_WIDTH-1:0] HiVAddrM;            // First byte of the next word (the high part)
    logic [DATA_WIDTH-1:0] MemVAddrM;           // Address of the part accessed this cycle
    mis_state_t MisState;                       // Which part is accessed
    logic MisHoldM;                             // A part is done but not the last: hold the pipeline
    logic MisNextM;                             // The current part completes this cycle
    logic [DATA_WIDTH-1:0] LoWordM;             // Low word of a crossing load
    logic [2*DATA_WIDTH-1:0] LoadWideM;         // Both words of a load, low word first
    logic [2*DATA_WIDTH-1:0] StoreWideM;        // Store data shifted to its bytes over two words
    logic [2*DATA_BYTES-1:0] ByteEnWideM;       // Store byte enables over two words
    logic [3:0] PartBytesM;                     // Bytes of the part checked this cycle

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
    logic [TLB_PA_W-1:0] DTLBPAddr;
    logic [PA_W-1:0] PAddrM;                    // Physical data address
    logic DataPageM;                            // Data page fault
    logic PtwFreeM;                             // No memory instruction or FENCE.I in MEM
    logic PtwReadEn, PtwAddrFault;
    logic [TLB_PA_W-1:0] PtwAddr;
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
    tlb #(.DATA_WIDTH(DATA_WIDTH), .ENTRIES(TLB_COUNT), .VPN_W(VPN_W), .VPN_IDX_W(VPN_IDX_W), .PPN_W(PPN_W), .ASID_W(ASID_W)) DTLB
    (
        .clk(clk),
        .rst(rst),
        .VAddr(MemVAddrM),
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

    always_comb
    begin
        AccessM    = !TrapPendingM;
        MemAccM    = ValidM && (MemReadM || MemWriteM) && AccessM;
        TranslateM = (SatpMode != Bare) && (DataMode != MachineMode);
        if (TranslateM)
        begin
            PAddrM = PA_W'(DTLBPAddr);
        end
        else
        begin
            PAddrM = PA_W'(MemVAddrM);
        end
        DTLBMissM  = MemAccM && TranslateM && !DTLBHit && !DTLBVAFault && !FaultD;
        PtwFreeM   = !(ValidM && (MemReadM || MemWriteM || FenceIM));
        ITLBWaitF  = ITLBMissF && !PtwFreeM;
    end

    // ─── Page-table walker (owns the D-cache port and the PMP while busy) ────
    ptw #(.DATA_WIDTH(DATA_WIDTH), .VPN_W(VPN_W), .VPN_IDX_W(VPN_IDX_W), .PPN_W(PPN_W), .ASID_W(ASID_W), .PTE_OFF_W(PTE_OFF_W)) PTW
    (
        .clk(clk),
        .rst(rst),
        .ReqI(ITLBMissF && PtwFreeM),
        .ReqD(DTLBMissM),
        .VAddrI(VAddrI),
        .VAddrD(MemVAddrM),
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

    // ─── PMP / PMA / D-cache request: the M access, or a PTE read while the walker is busy ─
    logic [PMPPA_W-1:0] PmpPAddrM;
    logic [1:0] PmpExtraM;                      // Granules after the first one the checked part touches
    priv_mode_t PmpModeM;
    logic [PA_W-1:0] PmaPAddrM;
    logic [ADDR_WIDTH-1:0] CacheAddrC;
    logic CacheReadEnC;

    always_comb
    begin
        PmpPAddrM    = PMPPA_W'(PAddrM);
        PmpExtraM    = 2'((5'(PAddrM[1:0]) + 5'(PartBytesM) - 5'd1) >> 2);
        PmpModeM     = DataMode;
        PmaPAddrM    = PAddrM;
        CacheAddrC   = PAddrM[ADDR_WIDTH-1:0];
        CacheReadEnC = CacheReadEnM;
        if (PTWBusy)
        begin
            PmpPAddrM    = PMPPA_W'(PtwAddr);
            PmpExtraM    = 2'(DATA_WIDTH == 64);       // RV64 PTE: 8 B (Priv §12.4)
            PmpModeM     = SupervisorMode;
            PmaPAddrM    = PA_W'(PtwAddr);
            CacheAddrC   = PtwAddr[ADDR_WIDTH-1:0];
            CacheReadEnC = PtwReadEn;
        end
    end

    // ─── Data PMP: the M access, or a PTE read (S-mode load of the PTE size) ─
    pmp #(.ENTRIES(PMP_COUNT), .ADDR_W(PMPADDR_W)) DataPmp
    (
        .PAddr(PmpPAddrM),
        .ExtraGrains(PmpExtraM),
        .IsFetch(1'b0),
        .IsStore(!PTWBusy && MemWriteM),
        .Mode(PmpModeM),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .Allow(DataPmpAllow)
    );

    // ─── Data PMA: same address as the PMP (Priv §3.6) ───────────────────────
    pma #(.PA_W(PA_W), .MAP(PMA_MAP)) DataPma
    (
        .PAddr(PmaPAddrM),
        .Exists(DataPmaExists),
        .Cacheable(DataPmaCacheable),
        .Executable(DataPmaExecutable),
        .Writable(DataPmaWritable),
        .AmoOk(DataPmaAmoOk)
    );
    always_comb
    begin
        unused_data_pma = DataPmaExecutable;
        // A PTE lives in cacheable main memory (Ssccptr); Cacheable implies Exists
        PtwAddrFault  = !DataPmpAllow || !DataPmaCacheable;
        // Missing region, store to the ROM, LR/SC/AMO outside main memory (Priv §3.6.3.1-2), or a
        // misaligned I/O access, which has side effects and is not split (Unpriv §2.6):
        // AMO* and SC carry MemWriteM, so the cause below is a store access fault; LR is a load
        DataPmaFaultM = !DataPmaExists || (MemWriteM && !DataPmaWritable) || (AmoM && !DataPmaAmoOk) ||
                        (MisalignedM && !DataPmaCacheable);

        // A non-canonical address, a walk fault or a page fault beats the PMP/PMA check of
        // the final address (Priv §12.4 / §12.3.2)
        DataPageM     = MemAccM && ((TranslateM && DTLBVAFault) || (TranslateM && DTLBHit && DTLBPageFault) ||
                                    (FaultD && !FaultAccD));
        // UcDone && UcErr: the bus answered this M instruction with an error (precise access fault).
        // UcErr is a register, so DataExcM -> AccessOkM -> UncachedM is not a loop.
        DataExcM      = DataPageM || (UcDone && UcErr) ||
                        (MemAccM && ((FaultD && FaultAccD) ||
                                     ((!TranslateM || DTLBHit) && (!DataPmpAllow || DataPmaFaultM))));
        if (MemWriteM)
        begin
            if (DataPageM)
                DataExcCauseM = StorePageFault;
            else
                DataExcCauseM = StoreAccessFault;
        end
        else
        begin
            if (DataPageM)
                DataExcCauseM = LoadPageFault;
            else
                DataExcCauseM = LoadAccessFault;
        end
        AccessOkM     = AccessM && !DataExcM && !DTLBMissM;
    end

    // ─── Uncached (I/O) access: a PTE read is cacheable by construction (PtwAddrFault) ──
    always_comb
    begin
        UncachedM = AccessOkM && (MemReadM || MemWriteM) && !PTWBusy && !DataPmaCacheable;
        // The cache can finish a refill burst after its CacheHit (read-through): the uncached
        // port starts only when the cache has no AXI transfer pending or in flight.
        CacheAxiBusy = CARValid || CAWValid || CWValid || CRdOut || CWrOut;
        UcReq        = UncachedM && !UcBusy && !CacheAxiBusy;
    end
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
    always_comb
    begin
        if (UncachedM)
        begin
            ReadDataM = UcRData;
        end
        else
        begin
            ReadDataM = CacheDataC;
        end
    end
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
    always_comb
    begin
        CPUFlushAll = AccessM && ValidM && FenceIM && (FenceState == FENCE_IDLE);
        CPUInvalidateAll = (FenceState == FENCE_FLUSH) && CPUFlushDone;
        FenceIRestartM = (FenceState == FENCE_INVALIDATE) && CPUInvalidateDone;
        FenceIBusyM = AccessM && ValidM && FenceIM && !FenceIRestartM;
    end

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
        if (CrossWordM && (MisState == MisHi))
        begin
            LoadWideM = {ReadDataM, LoWordM};             // MisHi: high word now, low word latched (written only once MisLo has run)
        end
        else
        begin
            LoadWideM = {{DATA_WIDTH{1'b0}}, ReadDataM};
        end
        ShiftedM = DATA_WIDTH'(LoadWideM >> (8 * ByteOffsetM));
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

    // ─── Store lanes and byte enables: the data shifted to its bytes over two words ──
    always_comb
    begin
        StoreWideM  = (2*DATA_WIDTH)'(StoreSrcM) << (8 * ByteOffsetM);
        ByteEnWideM = (2*DATA_BYTES)'(SizeMaskM) << ByteOffsetM;
        if (MisState == MisHi)
        begin
            StoreDataM = StoreWideM[2*DATA_WIDTH-1:DATA_WIDTH];
            ByteEnM    = ByteEnWideM[2*DATA_BYTES-1:DATA_BYTES];
        end
        else
        begin
            StoreDataM = StoreWideM[DATA_WIDTH-1:0];
            ByteEnM    = ByteEnWideM[DATA_BYTES-1:0];
        end
    end

    // ─── Misaligned split (Unpriv §2.6: misaligned accesses in main memory succeed) ──
    always_comb
    begin
        SizeM       = 4'd1 << funct3M[1:0];
        SizeMaskM   = 8'((9'd1 << SizeM) - 9'd1);
        ByteOffsetM = ALUOutM[BYTE_OFF_W-1:0];
        PageOffM    = ALUOutM[PAGE_OFF_W-1:0];
        MisalignedM = (ALUOutM[2:0] & 3'(SizeM - 4'd1)) != 3'd0;
        // LR/SC/AMO never get here misaligned: they trap in EX (Unpriv §13.2, §13.4)
        CrossWordM  = MemAccM && !AmoM && ((5'(ByteOffsetM) + 5'(SizeM)) > 5'(DATA_BYTES));
        CrossPageM  = CrossWordM && ((13'(PageOffM) + 13'(SizeM)) > 13'(1 << PAGE_OFF_W));
        HiVAddrM    = {ALUOutM[DATA_WIDTH-1:BYTE_OFF_W] + 1'b1, BYTE_OFF_W'(0)};
        if (MisState == MisHi)
        begin
            MemVAddrM  = HiVAddrM;
            DataTvalM  = HiVAddrM;
            // the bytes beyond the low word
            PartBytesM = SizeM - (4'(DATA_BYTES) - 4'(ByteOffsetM));
        end
        else
        begin
            MemVAddrM  = ALUOutM;
            DataTvalM  = ALUOutM;
            if (CrossPageM)
            begin
                PartBytesM = 4'(13'(1 << PAGE_OFF_W) - 13'(PageOffM));    // up to the end of the page
            end
            else
            begin
                PartBytesM = SizeM;                                       // the whole access
            end
        end
        // The part is done: checked (store in MisLo), read, or written
        MisNextM = CrossWordM && AccessOkM && !PTWBusy && CacheHitC;
        // MisLo (both) and MisHi (store) are never the last part
        MisHoldM = CrossWordM && AccessOkM && ((MisState == MisLo) || ((MisState == MisHi) && MemWriteM));
    end

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            MisState <= MisLo;
        end
        else if (!StallW)
        begin
            MisState <= MisLo;                              // the instruction leaves MEM
        end
        else if (MisNextM)
        begin
            case (MisState)
                MisLo:
                begin
                    MisState <= MisHi;
                end
                MisHi:
                begin
                    if (MemWriteM)
                    begin
                        MisState <= MisLoWr;
                    end
                end
                default:
                begin
                    MisState <= MisState;
                end
            endcase
        end
    end

    always_ff @(posedge clk)
    begin
        if (MisNextM && (MisState == MisLo))
        begin
            LoWordM <= ReadDataM;
        end
    end

    // ─── A extension: access control ─────────────────────────────────────────
    always_comb
    begin
        IsLrM = AccessOkM && AmoM && (AmoOpM == AMO_LR); // Load-Reserved instruction
        IsScM = AccessOkM && AmoM && (AmoOpM == AMO_SC); // Store-Conditional instruction
        IsRmwM = AccessOkM && AmoM && !IsLrM && !IsScM; // Read-Modify-Write AMO* instruction
        ScOkM = ResValid && (ResAddr == PAddrM);                  // Reservation is on the physical address

        // AMO* reads first, then writes; a failed SC does not write; nothing
        // touches the cache again once an SC / AMO* is done.
        CacheReadEnM = AccessOkM && MemReadM && !UncachedM && !AtomicDone && !(IsRmwM && AmoWritePhase);
        // A crossing store writes nothing in MisLo: its high part must pass first
        CacheWriteEnM = AccessOkM && MemWriteM && !UncachedM && !AtomicDone && !(CrossWordM && (MisState == MisLo));
        if (IsRmwM)
            CacheWriteEnM = CacheWriteEnM && AmoWritePhase;
        else
            CacheWriteEnM = CacheWriteEnM && (!IsScM || ScOkM);

        RmwReadDoneM = IsRmwM && !AtomicDone && !AmoWritePhase && CacheHitC;
        AtomicDoneNowM = (IsScM || (IsRmwM && AmoWritePhase)) && !AtomicDone && CacheHitC;

        // The read half of an AMO* is never the last cycle in MEM
        if (UncachedM)
            CacheHitM = UcDone;
        else
            CacheHitM = CacheHitC && !(IsRmwM && !AmoWritePhase && !AtomicDone) && !MisHoldM;

        if (IsRmwM)
            StoreSrcM = AmoNewM;
        else
            StoreSrcM = WriteDataM;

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
        .CPUAddr(CacheAddrC),
        .CPUWriteData(StoreDataM),
        .CPUByteEn(ByteEnM),
        .CPUWriteEn(CacheWriteEnM),
        .CPUReadEn(CacheReadEnC),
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

    always_comb
    begin
        if (UcBusy)
        begin
            MAWAddr = UAWAddr;
            MAWLen = UAWLen;
            MAWSize = UAWSize;
            MAWBurst = UAWBurst;
            MAWValid = UAWValid;
            MWData = UWData;
            MWStrb = UWStrb;
            MWLast = UWLast;
            MWValid = UWValid;
            MBReady = UBReady;
            MARAddr = UARAddr;
            MARLen = UARLen;
            MARSize = UARSize;
            MARBurst = UARBurst;
            MARValid = UARValid;
            MRReady = URReady;
        end
        else
        begin
            MAWAddr = CAWAddr;
            MAWLen = CAWLen;
            MAWSize = CAWSize;
            MAWBurst = CAWBurst;
            MAWValid = CAWValid;
            MWData = CWData;
            MWStrb = CWStrb;
            MWLast = CWLast;
            MWValid = CWValid;
            MBReady = CBReady;
            MARAddr = CARAddr;
            MARLen = CARLen;
            MARSize = CARSize;
            MARBurst = CARBurst;
            MARValid = CARValid;
            MRReady = CRReady;
        end
    end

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
            if(FpLoadM)
                FPUOutW <= FLP_WIDTH'(ResultDataM);   // FLW: low word of the load; sign extension above bit 31 is dropped
            else
                FPUOutW <= FPUOutM;
            MoveOperationW <= MoveOperationM;
            FPURegWriteW <= FPURegWriteM;
        end
    end
    
endmodule

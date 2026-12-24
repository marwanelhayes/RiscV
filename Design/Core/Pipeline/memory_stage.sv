import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_processor as Memory and in mem_top as DUT.
module memory_stage
#(
    parameter int   DATA_WIDTH = 32,
    parameter int   ADDR_WIDTH = 32,
    parameter int   CACHE_TOTAL_LINES  = 32,
    parameter int   CACHE_WAY          = 1,
    parameter int   CACHE_LINE_WORDS   = 4,
    parameter bit   CACHE_READ_ONLY    = 0,
    parameter int   CACHE_AXI_SIZE     = 4,
    parameter pma_map_t PMA_MAP        = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                           IoBase: 64'h0, IoLimit: 64'h0},
    parameter int   TLB_COUNT          = 8,
    parameter int   PMP_COUNT          = 16,
    parameter int   PMPADDR_W          = 32,
    parameter int   ASID_W             = 9,
    parameter int   VPN_W              = 20,
    parameter int   VPN_IDX_W          = 10,
    parameter int   PPN_W              = 22,
    parameter int   PTE_OFF_W          = 2
)
(
    input clk,
    input rst,

    input exmem_t ExMemM,
    input TrapPendingM,
    input priv_mode_t DataMode,
    input logic [7:0] PmpCfg [PMP_COUNT],
    input logic [PMPADDR_W-1:0] PmpAddr [PMP_COUNT],
    input logic [PMPADDR_W:0] PmpNapotMask [PMP_COUNT],
    output logic DataExcM,
    output exc_cause_t DataExcCauseM,
    output logic [DATA_WIDTH-1:0] DataTvalM,

    input vm_mode_t SatpMode,
    input logic [ASID_W-1:0] SatpAsid,
    input logic [PPN_W-1:0] SatpPpn,
    input logic MStatusSUM,
    input logic MStatusMXR,
    input logic TLBFlush,
    input logic TLBFlushAnyVA,
    input logic TLBFlushAnyAsid,
    input logic [VPN_W-1:0] TLBFlushVPN,
    input logic [ASID_W-1:0] TLBFlushAsid,
    input logic ITLBMissF,
    input logic [DATA_WIDTH-1:0] VAddrI,
    input logic FaultClearI,
    output logic PTWBusy,
    output logic ITLBWaitF,
    output logic RefillI,
    output logic [VPN_W-1:0] RefillVPN,
    output logic [PPN_W-1:0] RefillPPN,
    output logic [2:0] RefillLevel,
    output logic [6:0] RefillFlags,
    output logic [ASID_W-1:0] RefillAsid,
    output logic FaultI,
    output logic FaultAccI,
    input logic [DATA_WIDTH-1:0] CsrOutM,

    input FlushW,
    input StallW,

    input CPUInvalidateDone,
    output logic CPUInvalidateAll,
    output logic FenceIBusyM,
    output logic FenceIRestartM,

    output memwb_t MemWbW,

    output logic [ADDR_WIDTH-1:0] MAWAddr,
    output logic [7:0]            MAWLen,
    output logic [CACHE_AXI_SIZE-1:0]   MAWSize,
    output axi_burst_t            MAWBurst,
    output logic                  MAWValid,
    input  logic                  MAWReady,

    output logic [DATA_WIDTH-1:0] MWData,
    output logic [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                  MWLast,
    output logic                  MWValid,
    input  logic                  MWReady,

    output logic                  MBReady,
    input  axi_resp_t             MBResp,
    input  logic                  MBValid,

    output logic [ADDR_WIDTH-1:0] MARAddr,
    output logic [7:0]            MARLen,
    output logic [CACHE_AXI_SIZE-1:0]   MARSize,
    output axi_burst_t            MARBurst,
    output logic                  MARValid,
    input  logic                  MARReady,

    output logic                  MRReady,
    input  logic [DATA_WIDTH-1:0] MRRData,
    input  axi_resp_t             MRRResp,
    input  logic                  MRRLast,
    input  logic                  MRRValid,

    output logic                 CacheHitM
);

    localparam int  PA_W               = (DATA_WIDTH == 64) ? 64 : 34;
    localparam int  TLB_PA_W           = PPN_W + 12;
    localparam int  PMPPA_W            = PMPADDR_W + 2;
    localparam int DATA_BYTES = DATA_WIDTH / 8;
    localparam int BYTE_OFF_W = $clog2(DATA_BYTES);
    localparam int PAGE_OFF_W = 12;
    localparam bit IS_RV32 = (DATA_WIDTH == 32);

    logic [DATA_WIDTH-1:0] ReadDataM;
    logic [DATA_WIDTH-1:0] LoadDataM;
    logic [DATA_WIDTH-1:0] StoreDataM;
    logic [DATA_BYTES-1:0] ByteEnM;
    logic [BYTE_OFF_W-1:0] ByteOffsetM;
    logic [DATA_WIDTH-1:0] ShiftedM;
    logic [63:0] FpLoadDataM;
    logic [2*DATA_WIDTH-1:0] StoreSrcWideM;

    logic [3:0] SizeM;
    logic [7:0] SizeMaskM;
    logic [PAGE_OFF_W-1:0] PageOffM;
    logic MisalignedM;
    logic CrossWordM;
    logic PastPageM;
    logic AtomicMisalignedM;
    logic AddrReadyM;
    logic AccFaultM;
    logic [DATA_WIDTH-1:0] HiVAddrM;
    logic [DATA_WIDTH-1:0] MemVAddrM;
    mis_state_t MisState;
    logic MisHoldM;
    logic MisNextM;
    logic [DATA_WIDTH-1:0] LoWordM;
    logic [2*DATA_WIDTH-1:0] LoadWideM;
    logic [2*DATA_WIDTH-1:0] StoreWideM;
    logic [2*DATA_BYTES-1:0] ByteEnWideM;
    logic [3:0] PartBytesM;

    logic AccessM;
    logic AccessOkM;
    logic DataPmpAllow;
    logic DataPmaExists, DataPmaCacheable, DataPmaWritable, DataPmaAmoOk;
    logic DataPmaExecutable;
    logic unused_data_pma;
    logic unused_exmem;
    logic DataPmaFaultM;

    logic MemAccM;
    logic TranslateM;
    logic DTLBHit, DTLBPageFault, DTLBVAFault, DTLBMissM;
    logic [TLB_PA_W-1:0] DTLBPAddr;
    logic [PA_W-1:0] PAddrM;
    logic DataPageM;
    logic PtwFreeM;
    logic PtwReadEn, PtwAddrFault;
    logic [TLB_PA_W-1:0] PtwAddr;
    logic RefillD, FaultD, FaultAccD;
    logic IsLrM, IsScM, IsRmwM;
    logic ScOkM;
    logic CacheReadEnM, CacheWriteEnM;
    logic CacheHitC;
    logic CacheBusErrC;
    logic LoadHoldM;
    logic BusErrHeldM;
    logic BusErrM;
    logic [DATA_WIDTH-1:0] CacheDataC;
    logic UncachedM;
    logic UcReq, UcBusy, UcDone, UcErr;
    logic CacheAxiBusy, CRdOut, CWrOut;
    logic [DATA_WIDTH-1:0] UcRData;
    logic [2:0] UcSizeM;
    logic RmwReadDoneM;
    logic AtomicDoneNowM;
    logic [DATA_WIDTH-1:0] AmoNewM;
    logic [DATA_WIDTH-1:0] StoreSrcM;
    logic [DATA_WIDTH-1:0] ResultDataM;
    logic ResValid;
    logic [PA_W-1:0] ResAddr;
    logic AmoWritePhase;
    logic AtomicDone;
    logic [DATA_WIDTH-1:0] AtomicResult;

    logic [ADDR_WIDTH-1:0] CAWAddr, UAWAddr, CARAddr, UARAddr;
    logic [7:0] CAWLen, UAWLen, CARLen, UARLen;
    logic [CACHE_AXI_SIZE-1:0] CAWSize, UAWSize, CARSize, UARSize;
    axi_burst_t CAWBurst, UAWBurst, CARBurst, UARBurst;
    logic CAWValid, UAWValid, CARValid, UARValid;
    logic [DATA_WIDTH-1:0] CWData, UWData;
    logic [(DATA_WIDTH/8)-1:0] CWStrb, UWStrb;
    logic CWLast, UWLast, CWValid, UWValid;
    logic CBReady, UBReady, CRReady, URReady;

    logic [PMPPA_W-1:0] PmpPAddrM;
    logic [1:0] PmpExtraM;
    priv_mode_t PmpModeM;
    logic [PA_W-1:0] PmaPAddrM;
    logic [ADDR_WIDTH-1:0] CacheAddrC;
    logic CacheReadEnC;

    fence_state_t FenceState;
    logic CPUFlushAll, CPUFlushDone;

    tlb #(.DATA_WIDTH(DATA_WIDTH), .ENTRIES(TLB_COUNT), .VPN_W(VPN_W), .VPN_IDX_W(VPN_IDX_W), .PPN_W(PPN_W), .ASID_W(ASID_W)) DTLB
    (
        .clk(clk),
        .rst(rst),
        .VAddr(MemVAddrM),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .IsFetch(1'b0),
        .IsStore(ExMemM.MemWriteM),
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

    // Selects the data physical address from the DTLB translation or the virtual address and flags a DTLB miss and a free page-table walker.
    always_comb
    begin
        AccessM    = !TrapPendingM;
        MemAccM    = ExMemM.ValidM && (ExMemM.MemReadM || ExMemM.MemWriteM) && AccessM;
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
        PtwFreeM   = !(ExMemM.ValidM && (ExMemM.MemReadM || ExMemM.MemWriteM || ExMemM.FenceIM));
        ITLBWaitF  = ITLBMissF && !PtwFreeM;
    end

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
        .PtwReadData(ReadDataM),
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
        .FaultClearD(!StallW),
        .PTWBusy(PTWBusy)
    );

    // Selects the address and mode for the PMP, PMA and cache checks, using the page-table walker address while the walker is busy.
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
            PmpExtraM    = 2'(DATA_WIDTH == 64);
            PmpModeM     = SupervisorMode;
            PmaPAddrM    = PA_W'(PtwAddr);
            CacheAddrC   = PtwAddr[ADDR_WIDTH-1:0];
            CacheReadEnC = PtwReadEn;
        end
    end

    pmp #(.ENTRIES(PMP_COUNT), .ADDR_W(PMPADDR_W)) DataPmp
    (
        .PAddr(PmpPAddrM),
        .ExtraGrains(PmpExtraM),
        .IsFetch(1'b0),
        .IsStore(!PTWBusy && ExMemM.MemWriteM),
        .Mode(PmpModeM),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .Allow(DataPmpAllow)
    );

    pma #(.PA_W(PA_W), .MAP(PMA_MAP)) DataPma
    (
        .PAddr(PmaPAddrM),
        .Exists(DataPmaExists),
        .Cacheable(DataPmaCacheable),
        .Executable(DataPmaExecutable),
        .Writable(DataPmaWritable),
        .AmoOk(DataPmaAmoOk)
    );
    // Collects the unread pipeline register members and the unused PMA flag.
    always_comb
    begin
        unused_exmem = ^{ExMemM.IsCompressedM, ExMemM.FpFlagsM};
    end

    // Derives the PTW address fault, the data page fault, the data access fault and the misaligned atomic cause from the DTLB, PMP, PMA, cache refill and uncached results.
    always_comb
    begin
        unused_data_pma = DataPmaExecutable;
        PtwAddrFault  = !DataPmpAllow || !DataPmaCacheable || CacheBusErrC;
        DataPmaFaultM = !DataPmaExists || (ExMemM.MemWriteM && !DataPmaWritable) || (ExMemM.AmoM && !DataPmaAmoOk) ||
                        (MisalignedM && !DataPmaCacheable);
        AddrReadyM    = !TranslateM || DTLBHit;
        AccFaultM     = (FaultD && FaultAccD) || (AddrReadyM && (!DataPmpAllow || DataPmaFaultM));

        DataPageM     = MemAccM && ((TranslateM && DTLBVAFault) || (TranslateM && DTLBHit && DTLBPageFault) ||
                                    (FaultD && !FaultAccD));
        BusErrM       = (CacheBusErrC && !PTWBusy) || BusErrHeldM;
        DataExcM      = DataPageM || (UcDone && UcErr) || BusErrM ||
                        (MemAccM && (AccFaultM || (AddrReadyM && ExMemM.AmoM && MisalignedM)));
        AtomicMisalignedM = ExMemM.AmoM && MisalignedM && (DataPageM || (PastPageM && !AccFaultM));
        if (ExMemM.MemWriteM)
        begin
            if (AtomicMisalignedM)
                DataExcCauseM = StoreAddrMisaligned;
            else if (DataPageM)
                DataExcCauseM = StorePageFault;
            else
                DataExcCauseM = StoreAccessFault;
        end
        else
        begin
            if (AtomicMisalignedM)
                DataExcCauseM = LoadAddrMisaligned;
            else if (DataPageM)
                DataExcCauseM = LoadPageFault;
            else
                DataExcCauseM = LoadAccessFault;
        end
        AccessOkM     = AccessM && !DataExcM && !DTLBMissM;
    end

    // Holds a refill bus error of the instruction in MEM until MEM advances.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            BusErrHeldM <= 1'b0;
        end
        else
        begin
            BusErrHeldM <= BusErrM && StallW;
        end
    end

    // Marks an access uncached when its PMA region is not cacheable and requests the uncached port when the cache AXI channels are idle.
    always_comb
    begin
        UncachedM = AccessOkM && (ExMemM.MemReadM || ExMemM.MemWriteM) && !PTWBusy && !DataPmaCacheable;
        CacheAxiBusy = CARValid || CAWValid || CWValid || CRdOut || CWrOut;
        UcReq        = UncachedM && !UcBusy && !CacheAxiBusy;
    end
    // Tracks outstanding cache AXI read and write transactions.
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
    // Selects the uncached or cache read data.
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
    // Selects the uncached access size from funct3.
    always_comb
    begin
        // Maps funct3 to the access size code.
        case (load_store_t'(ExMemM.funct3M))
            B, BU:  UcSizeM = 3'd0;
            HW, HWU: UcSizeM = 3'd1;
            W, WU:   UcSizeM = 3'd2;
            default: UcSizeM = 3'(BYTE_OFF_W);
        endcase
    end

    // Starts the data cache flush for FENCE.I and the invalidate after the flush completes.
    always_comb
    begin
        CPUFlushAll = AccessM && ExMemM.ValidM && ExMemM.FenceIM && (FenceState == FENCE_IDLE);
        CPUInvalidateAll = (FenceState == FENCE_FLUSH) && CPUFlushDone;
        FenceIRestartM = (FenceState == FENCE_INVALIDATE) && CPUInvalidateDone;
        FenceIBusyM = AccessM && ExMemM.ValidM && ExMemM.FenceIM && !FenceIRestartM;
    end

    // Steps the FENCE.I FSM through idle, flush and invalidate.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
            FenceState <= FENCE_IDLE;
        else
        begin
            // Advances the FENCE.I state on flush start, invalidate and restart.
            case (FenceState)
                FENCE_IDLE:       if (CPUFlushAll)       FenceState <= FENCE_FLUSH;
                FENCE_FLUSH:      if (CPUInvalidateAll)   FenceState <= FENCE_INVALIDATE;
                FENCE_INVALIDATE: if (FenceIRestartM)    FenceState <= FENCE_IDLE;
                default:                                 FenceState <= FENCE_IDLE;
            endcase
        end
    end

    // Aligns the loaded word by the byte offset and extends it by sign or zero according to funct3.
    always_comb
    begin
        if (CrossWordM && (MisState == MisHi))
        begin
            LoadWideM = {ReadDataM, LoWordM};
        end
        else
        begin
            LoadWideM = {{DATA_WIDTH{1'b0}}, ReadDataM};
        end
        ShiftedM = DATA_WIDTH'(LoadWideM >> (8 * ByteOffsetM));
        FpLoadDataM = {32'hFFFFFFFF, ShiftedM[31:0]};
        if (load_store_t'(ExMemM.funct3M) == D)
        begin
            FpLoadDataM = 64'(LoadWideM >> (8 * ByteOffsetM));
        end
        // Extends the loaded value by sign or zero according to funct3.
        case(load_store_t'(ExMemM.funct3M))
            B:       LoadDataM = DATA_WIDTH'(signed'(ShiftedM[7:0]));
            HW:      LoadDataM = DATA_WIDTH'(signed'(ShiftedM[15:0]));
            W:       LoadDataM = DATA_WIDTH'(signed'(ShiftedM[31:0]));
            BU:      LoadDataM = DATA_WIDTH'(ShiftedM[7:0]);
            HWU:     LoadDataM = DATA_WIDTH'(ShiftedM[15:0]);
            WU:      LoadDataM = DATA_WIDTH'(ShiftedM[31:0]);
            default: LoadDataM = ShiftedM;
        endcase
    end

    // Shifts the store data to its byte lanes over two words and forms the byte enables.
    always_comb
    begin
        StoreSrcWideM = (2*DATA_WIDTH)'(StoreSrcM);
        if (IS_RV32 && (load_store_t'(ExMemM.funct3M) == D))
        begin
            StoreSrcWideM = (2*DATA_WIDTH)'(ExMemM.FpStoreDataM);
        end
        StoreWideM  = StoreSrcWideM << (8 * ByteOffsetM);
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

    // Splits an access that crosses a word boundary into two accesses, since misaligned accesses in main memory succeed.
    always_comb
    begin
        SizeM       = 4'd1 << ExMemM.funct3M[1:0];
        SizeMaskM   = 8'((9'd1 << SizeM) - 9'd1);
        ByteOffsetM = ExMemM.ALUOutM[BYTE_OFF_W-1:0];
        PageOffM    = ExMemM.ALUOutM[PAGE_OFF_W-1:0];
        MisalignedM = ((ExMemM.ALUOutM[2:0] & 3'(SizeM - 4'd1)) != 3'd0) || (SizeM > 4'(DATA_BYTES));
        CrossWordM  = MemAccM && !ExMemM.AmoM &&((5'(ByteOffsetM) + 5'(SizeM)) > 5'(DATA_BYTES));
        PastPageM   = (13'(PageOffM) + 13'(SizeM)) > 13'(1 << PAGE_OFF_W);
        HiVAddrM    = {ExMemM.ALUOutM[DATA_WIDTH-1:BYTE_OFF_W] + 1'b1, BYTE_OFF_W'(0)};
        if (MisState == MisHi)
        begin
            MemVAddrM  = HiVAddrM;
            DataTvalM  = HiVAddrM;
            PartBytesM = SizeM - (4'(DATA_BYTES) - 4'(ByteOffsetM));
        end
        else
        begin
            MemVAddrM  = ExMemM.ALUOutM;
            DataTvalM  = ExMemM.ALUOutM;
            if (PastPageM)
            begin
                PartBytesM = 4'(13'(1 << PAGE_OFF_W) - 13'(PageOffM));
            end
            else
            begin
                PartBytesM = SizeM;
            end
        end
        MisNextM = CrossWordM && AccessOkM && !PTWBusy && CacheHitC;
        MisHoldM = CrossWordM && AccessOkM && ((MisState == MisLo) || ((MisState == MisHi) && ExMemM.MemWriteM));
    end

    // Steps the misaligned access FSM through the low word, the high word and the write phases.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            MisState <= MisLo;
        end
        else if (!StallW)
        begin
            MisState <= MisLo;
        end
        else if (MisNextM)
        begin
            // Selects the next misaligned access state from the current state and the access type.
            case (MisState)
                MisLo:
                begin
                    MisState <= MisHi;
                end
                MisHi:
                begin
                    if (ExMemM.MemWriteM)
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

    // Latches the low word of a misaligned load.
    always_ff @(posedge clk)
    begin
        if (MisNextM && (MisState == MisLo))
        begin
            LoWordM <= ReadDataM;
        end
    end

    // Decodes LR, SC and read-modify-write AMO access and enables the cache read, write and read hold.
    always_comb
    begin
        IsLrM = AccessOkM && ExMemM.AmoM && (ExMemM.AmoOpM == AMO_LR);
        IsScM = AccessOkM && ExMemM.AmoM && (ExMemM.AmoOpM == AMO_SC);
        IsRmwM = AccessOkM && ExMemM.AmoM && !IsLrM && !IsScM;
        ScOkM = ResValid && (ResAddr == PAddrM);

        CacheReadEnM = AccessOkM && ExMemM.MemReadM && !UncachedM && !AtomicDone && !(IsRmwM && AmoWritePhase);
        CacheWriteEnM = AccessOkM && ExMemM.MemWriteM &&!UncachedM && !AtomicDone && !(CrossWordM && (MisState == MisLo));
        if (IsRmwM)
            CacheWriteEnM = CacheWriteEnM && AmoWritePhase;
        else
            CacheWriteEnM = CacheWriteEnM && (!IsScM || ScOkM);

        RmwReadDoneM = IsRmwM && !AtomicDone && !AmoWritePhase && CacheHitC;
        AtomicDoneNowM = (IsScM || (IsRmwM && AmoWritePhase)) && !AtomicDone && CacheHitC;

        if (UncachedM)
            CacheHitM = UcDone;
        else
            CacheHitM = CacheHitC && !(IsRmwM && !AmoWritePhase && !AtomicDone) && !MisHoldM;
        LoadHoldM = CacheReadEnM && CacheHitM && StallW && !PTWBusy;

        if (IsRmwM)
            StoreSrcM = AmoNewM;
        else
            StoreSrcM = ExMemM.WriteDataM;

        if(IsRmwM || AtomicDone)
            ResultDataM = AtomicResult;
        else if(IsScM)
            ResultDataM = DATA_WIDTH'(!ScOkM);
        else
            ResultDataM = LoadDataM;
    end

    // Registers the LR/SC reservation and sequences the AMO read-modify-write phases.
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
                AtomicResult <= LoadDataM;
            end

            if (AtomicDoneNowM)
            begin
                AmoWritePhase <= 1'b0;
                AtomicDone <= StallW;
                if (IsScM)
                    AtomicResult <= DATA_WIDTH'(!ScOkM);
            end
            else if (!StallW)
            begin
                AtomicDone <= 1'b0;
                AmoWritePhase <= 1'b0;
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

    amo_unit #(.DATA_WIDTH(DATA_WIDTH)) AmoUnit
    (
        .AmoOp(ExMemM.AmoOpM),
        .IsWord(load_store_t'(ExMemM.funct3M) == W),
        .OldData(AtomicResult),
        .SrcData(ExMemM.WriteDataM),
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
        .CPUHold(LoadHoldM),
        .CPUBusError(CacheBusErrC),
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

    uncached_port #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE)
    ) UcPort (
        .clk(clk),
        .rst(rst),
        .Req(UcReq),
        .IsWrite(ExMemM.MemWriteM),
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

    // Selects the cache or uncached port channels onto the AXI master.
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

    // Registers the MEM/WB pipeline stage.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            MemWbW <= MEMWB_RESET;
        end
        else if (FlushW)
        begin
            MemWbW <= MEMWB_RESET;
        end
        else if (!StallW)
        begin
            MemWbW.ValidW <= ExMemM.ValidM;
            MemWbW.ReadDataW <= ResultDataM;
            MemWbW.RegWriteW <= ExMemM.RegWriteM;
            MemWbW.SelectorW <= ExMemM.SelectorM;
            MemWbW.RdW <= ExMemM.RdM;
            MemWbW.PCPlus4W <= ExMemM.PCPlus4M;
            MemWbW.ALUOutW <= ExMemM.ALUOutM;
            MemWbW.CsrOutW <= CsrOutM;
            MemWbW.RdFW <= ExMemM.RdFM;
            if(ExMemM.FpLoadM)
                MemWbW.FPUOutW <= FpLoadDataM;
            else
                MemWbW.FPUOutW <= ExMemM.FPUOutM;
            MemWbW.MoveOperationW <= ExMemM.MoveOperationM;
            MemWbW.FPURegWriteW <= ExMemM.FPURegWriteM;
        end
    end

endmodule

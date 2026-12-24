import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_processor as Fetch and in fetch_top as DUT.
module fetch_stage
#(
    parameter int  DATA_WIDTH         = 32,
    parameter int  ADDR_WIDTH         = 32,
    parameter int  CACHE_TOTAL_LINES  = 32,                          
    parameter int  CACHE_WAY          = 1,                          
    parameter int  CACHE_LINE_WORDS   = 4,                           
    parameter bit  CACHE_READ_ONLY    = 1'b1,                         
    parameter int  CACHE_AXI_SIZE     = 4,
    parameter pma_map_t PMA_MAP       = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                         IoBase: 64'h0, IoLimit: 64'h0},
    parameter int  INSTR_W            = 32,
    parameter int  TLB_COUNT          = 8,
    parameter int  PMP_COUNT          = 16,
    parameter int  PMPADDR_W          = 32,
    parameter int  ASID_W             = 9,
    parameter int  VPN_W              = 20,
    parameter int  VPN_IDX_W          = 10,
    parameter int  PPN_W              = 22
)
(
    input clk,
    input rst,

    input [DATA_WIDTH-1:0] PCF,
    input priv_mode_t PrivMode,
    input logic [7:0] PmpCfg [PMP_COUNT],
    input logic [PMPADDR_W-1:0] PmpAddr [PMP_COUNT],
    input logic [PMPADDR_W:0] PmpNapotMask [PMP_COUNT],

    input vm_mode_t SatpMode,
    input logic [ASID_W-1:0] SatpAsid,
    input logic MStatusSUM,
    input logic MStatusMXR,
    input logic TLBFlush,
    input logic TLBFlushAnyVA,
    input logic TLBFlushAnyAsid,
    input logic [VPN_W-1:0] TLBFlushVPN,
    input logic [ASID_W-1:0] TLBFlushAsid,
    input logic RefillI,
    input logic [VPN_W-1:0] RefillVPN,
    input logic [PPN_W-1:0] RefillPPN,
    input logic [2:0] RefillLevel,
    input logic [6:0] RefillFlags,
    input logic [ASID_W-1:0] RefillAsid,
    input logic FaultI,
    input logic FaultAccI,
    output logic ITLBMissF,
    output logic FaultClearI,

    input StallD,
    input FlushD,
    input FenceIM,
    input CPUInvalidateAll,
    output logic CPUInvalidateDone,

    output ifid_t IfIdD,

    output logic [DATA_WIDTH-1:0] PCPlus4F,
    output logic [DATA_WIDTH-1:0] FetchVAddrF,
    
    output logic [ADDR_WIDTH-1:0] MAWAddr,
    output logic [7:0]            MAWLen,
    output logic [CACHE_AXI_SIZE-1: 0]   MAWSize,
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

    output logic                 CacheHitF
);

    localparam int PA_W               = (DATA_WIDTH == 64) ? 64 : 34;
    localparam int TLB_PA_W           = PPN_W + 12;
    localparam int PMPPA_W            = PMPADDR_W + 2;
    localparam logic [INSTR_W-1:0] NOP = 32'h00_00_00_13;
    localparam int BOFF_W             = $clog2(DATA_WIDTH/8);

    logic [DATA_WIDTH-1:0] CacheWordF;
    logic [INSTR_W-1:0] InstructionF;
    logic CacheHitRawF;
    logic CacheBusErrF;
    logic FetchHoldF;
    logic BusErrHeldF;
    logic BusErrF;
    logic FetchReadF;
    logic PcUpperF;
    logic BufValidF;
    logic [15:0] BufParcelF;
    logic [DATA_WIDTH-1:1] BufAddrF;
    logic [1:0] BufOpF;
    logic BufHitF;
    logic HiFetchF;
    logic [BOFF_W-2:0] ParcelIdxF;
    logic [BOFF_W-2:0] ParcelUpIdxF;
    logic [15:0] ParcelF;
    logic [15:0] ParcelUpF;
    logic [1:0] OpF;
    logic CompressedF;
    logic SplitF;
    logic BufFillF;
    logic [INSTR_W-1:0] ExpandedF;
    logic FetchExcF;
    logic FetchPageF;
    logic FetchPmpAllow;
    logic FetchPmaExecutable;
    logic FetchPmaExists, FetchPmaCacheable, FetchPmaWritable, FetchPmaAmoOk;
    logic unused_fetch_pma;
    logic TranslateF;
    logic ITLBHit, ITLBPageFault, ITLBVAFault;
    logic [TLB_PA_W-1:0] ITLBPAddr;
    logic [PA_W-1:0] PAddrF;

    // Selects the instruction parcel and the fetch address from the PC and the parcel buffer.
    always_comb
    begin
        PcUpperF = PCF[1];
        BufOpF   = BufParcelF[1:0];
        BufHitF  = BufValidF && (BufAddrF == PCF[DATA_WIDTH-1:1]);
        HiFetchF = PcUpperF && BufHitF && (BufOpF == 2'b11);
        if (HiFetchF)
        begin
            FetchVAddrF = PCF + DATA_WIDTH'(2);
        end
        else
        begin
            FetchVAddrF = PCF;
        end
        ParcelIdxF   = FetchVAddrF[BOFF_W-1:1];
        ParcelUpIdxF = ParcelIdxF | (BOFF_W-1)'(1);
        ParcelF      = CacheWordF[16*ParcelIdxF +: 16];
        ParcelUpF    = CacheWordF[16*ParcelUpIdxF +: 16];
        OpF          = ParcelF[1:0];
    end

    c_expander #(.DATA_WIDTH(DATA_WIDTH), .INSTR_W(INSTR_W)) Expander
    (
        .Parcel(ParcelF),
        .Expanded(ExpandedF)
    );

    tlb #(.DATA_WIDTH(DATA_WIDTH), .ENTRIES(TLB_COUNT), .VPN_W(VPN_W), .VPN_IDX_W(VPN_IDX_W), .PPN_W(PPN_W), .ASID_W(ASID_W)) ITLB
    (
        .clk(clk),
        .rst(rst),
        .VAddr(FetchVAddrF),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .IsFetch(1'b1),
        .IsStore(1'b0),
        .Mode(PrivMode),
        .Sum(MStatusSUM),
        .Mxr(MStatusMXR),
        .TLBHit(ITLBHit),
        .PAddr(ITLBPAddr),
        .PageFault(ITLBPageFault),
        .VAFault(ITLBVAFault),
        .RefillEn(RefillI),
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

    // Selects the fetch physical address from the ITLB translation or the virtual address and flags an ITLB miss.
    always_comb
    begin
        TranslateF  = (SatpMode != Bare) && (PrivMode != MachineMode);
        if (TranslateF)
        begin
            PAddrF = PA_W'(ITLBPAddr);
        end
        else
        begin
            PAddrF = PA_W'(FetchVAddrF);
        end
        ITLBMissF   = TranslateF && !ITLBHit && !ITLBVAFault && !FaultI;
        FaultClearI = FlushD;
    end

    pmp #(.ENTRIES(PMP_COUNT), .ADDR_W(PMPADDR_W)) FetchPmp
    (
        .PAddr(PMPPA_W'(PAddrF)),
        .ExtraGrains(2'd0),
        .IsFetch(1'b1),
        .IsStore(1'b0),
        .Mode(PrivMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .Allow(FetchPmpAllow)
    );
    pma #(.PA_W(PA_W), .MAP(PMA_MAP)) FetchPma
    (
        .PAddr(PAddrF),
        .Exists(FetchPmaExists),
        .Cacheable(FetchPmaCacheable),
        .Executable(FetchPmaExecutable),
        .Writable(FetchPmaWritable),
        .AmoOk(FetchPmaAmoOk)
    );
    // Derives the fetch page-fault and access-fault exception from the ITLB, PMP, PMA and cache refill results.
    always_comb
    begin
        unused_fetch_pma = ^{FetchPmaExists, FetchPmaCacheable, FetchPmaWritable, FetchPmaAmoOk};
        FetchPageF = (TranslateF && ITLBVAFault) || (TranslateF && ITLBHit && ITLBPageFault) || (FaultI && !FaultAccI);
        BusErrF    = CacheBusErrF || BusErrHeldF;
        FetchExcF  = FetchPageF || BusErrF ||
                     (FaultI && FaultAccI) ||
                     ((!TranslateF || ITLBHit) && (!FetchPmpAllow || !FetchPmaExecutable));
    end

    // Holds a refill bus error of the fetched instruction until the fetch advances.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            BusErrHeldF <= 1'b0;
        end
        else
        begin
            BusErrHeldF <= BusErrF && StallD && !FlushD;
        end
    end

    // Assembles the 16-bit or 32-bit instruction, its compressed expansion and the next sequential PC.
    always_comb
    begin
        FetchReadF  = !FenceIM && !ITLBMissF && !FetchExcF;
        CompressedF = !HiFetchF && FetchReadF && CacheHitRawF && (OpF != 2'b11);
        SplitF      = PcUpperF && !HiFetchF && FetchReadF && CacheHitRawF && (OpF == 2'b11);
        CacheHitF   = CacheHitRawF && !SplitF;
        FetchHoldF  = FetchReadF && CacheHitF && StallD && !FlushD;
        BufFillF    = FetchReadF && CacheHitRawF && (!StallD || SplitF);
        if (HiFetchF)
        begin
            InstructionF = {ParcelF, BufParcelF};
        end
        else if (CompressedF)
        begin
            InstructionF = ExpandedF;
        end
        else
        begin
            InstructionF = {ParcelUpF, ParcelF};
        end
        if (CompressedF)
        begin
            PCPlus4F = PCF + DATA_WIDTH'(2);
        end
        else
        begin
            PCPlus4F = PCF + DATA_WIDTH'(4);
        end
    end

    // Registers the parcel buffer valid flag, which clears on a flush and sets on a buffer fill.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            BufValidF <= 1'b0;
        end
        else if (FlushD)
        begin
            BufValidF <= 1'b0;
        end
        else if (BufFillF)
        begin
            BufValidF <= 1'b1;
        end
    end

    // Latches the buffered upper parcel and its address on a buffer fill.
    always_ff @(posedge clk)
    begin
        if (BufFillF)
        begin
            BufParcelF <= ParcelUpF;
            BufAddrF   <= {FetchVAddrF[DATA_WIDTH-1:2], 1'b1};
        end
    end

    cache #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .TOTAL_LINES(CACHE_TOTAL_LINES),
        .WAY(CACHE_WAY),
        .LINE_WORDS(CACHE_LINE_WORDS),
        .READ_ONLY(CACHE_READ_ONLY),
        .AXI_SIZE(CACHE_AXI_SIZE)
    ) ICache (
                    
        .clk(clk),
        .rst(rst),
        .CPUAddr(PAddrF[ADDR_WIDTH-1:0]),
        .CPUWriteData('0),
        .CPUByteEn('0),
        .CPUWriteEn(1'b0),
        .CPUReadEn(FetchReadF),
        .CPUFlushAll(1'b0),
        .CPUFlushDone(),
        .CPUInvalidateAll(CPUInvalidateAll),
        .CPUInvalidateDone(CPUInvalidateDone),
        .CPUReadData(CacheWordF),
        .CacheHit(CacheHitRawF),
        .CPUHold(FetchHoldF),
        .CPUBusError(CacheBusErrF),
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

    // Registers the IF/ID pipeline stage, holding it on a stall and clearing it on a flush.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            IfIdD <= IFID_RESET;
        end
        else if(FlushD)
        begin
            IfIdD <= IFID_RESET;
            IfIdD.FetchExcCauseD <= IfIdD.FetchExcCauseD;
        end
        else if(!StallD)
        begin
            IfIdD.PCPlus4D <= PCPlus4F;
            IfIdD.IsCompressedD <= CompressedF;
            if (FetchExcF)
                IfIdD.InstructionD <= NOP;
            else
                IfIdD.InstructionD <= InstructionF;
            IfIdD.ValidD <= 1'b1;
            IfIdD.FetchExcD <= FetchExcF;
            IfIdD.FetchExcHiD <= HiFetchF && FetchExcF;
            if (FetchPageF)
                IfIdD.FetchExcCauseD <= InstrPageFault;
            else
                IfIdD.FetchExcCauseD <= InstrAccessFault;
        end
    end

endmodule

// =============================================================================
// fetch_stage.sv
// -----------------------------------------------------------------------------
// Instruction Fetch stage of the RISC-V 5-stage pipeline.
//
// Responsibilities:
//   - Fetch instructions through the I-cache using PC (XLEN wide)
//   - Translate PC through the ITLB in S/U mode when satp.MODE != Bare (Sv32,
//     Sv39, Sv48, Sv57); a non-canonical PC is a page fault; a miss asks the
//     shared walker (memory_stage) and fetches nothing
//   - Check the physical fetch address against PMP and RAM (access fault) and
//     carry fetch page/access faults down the pipeline with a NOP
//   - Fetch parcel by parcel (Unpriv §27.1: IALIGN = 16): each access reads the
//     4-byte grain holding FetchVAddrF; a 32-bit instruction at PC[1] = 1
//     straddles two grains. A parcel buffer keeps the upper parcel of the last
//     accessed grain, so a straddle in straight-line code takes one access (at
//     PC + 2); after a redirect it takes two (the first fills the buffer)
//   - Expand 16-bit instructions to their 32-bit equivalents (c_expander)
//   - Compute next sequential PC (PC + 2 or PC + 4)
//   - Handle pipeline stalls and flushes from hazard unit
//   - Output instruction and PC to decode stage
//
// Instantiates:
//   - c_expander: 16-bit to 32-bit expansion
//   - cache: L1 instruction cache
//   - tlb: instruction TLB
//   - pmp: fetch PMP check
// =============================================================================
import shared_pkg::*;

module fetch_stage
#(
    parameter int  DATA_WIDTH         = 32,     // XLEN (also the I-cache word width)
    parameter int  ADDR_WIDTH         = 32,     // Physical address width
    parameter int  CACHE_TOTAL_LINES  = 32,                          
    parameter int  CACHE_WAY          = 1,                          
    parameter int  CACHE_LINE_WORDS   = 4,                           
    parameter bit  CACHE_READ_ONLY    = 1'b1,                         
    parameter int  CACHE_AXI_SIZE     = 4,
    parameter pma_map_t PMA_MAP       = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                         IoBase: 64'h0, IoLimit: 64'h0},   // Platform memory map (PMA)
    parameter int  INSTR_W        = 32,     // Instructions are 32-bit at any XLEN
    parameter int  TLB_COUNT          = 8,      // ITLB entries
    parameter int  PMP_COUNT          = 16,     // PMP entries
    parameter int  PMPADDR_W          = 32,     // pmpaddr width: 32 / 54
    parameter int  ASID_W             = 9,      // ASIDMAX: 9 / 16
    parameter int  VPN_W              = 20,     // widest VPN: 20 / 45
    parameter int  VPN_IDX_W          = 10,     // VPN bits per level: 10 / 9
    parameter int  PPN_W              = 22      // PTE PPN bits: 22 / 44
)
(
    // ── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ── Program counter from previous stage ──────────────────────────────────
    input [DATA_WIDTH-1:0] PCF,
    input priv_mode_t PrivMode,
    input logic [7:0] PmpCfg [PMP_COUNT],
    input logic [PMPADDR_W-1:0] PmpAddr [PMP_COUNT],

    // ── Translation (Sv32 / Sv39 / Sv48 / Sv57) ──────────────────────────────
    input vm_mode_t SatpMode,                    // satp.MODE
    input logic [ASID_W-1:0] SatpAsid,       // satp.ASID
    input logic MStatusSUM,                      // mstatus.SUM
    input logic MStatusMXR,                      // mstatus.MXR
    input logic TLBFlush,                        // SFENCE.VMA or satp MODE change
    input logic TLBFlushAnyVA,                   // ... every address
    input logic TLBFlushAnyAsid,                 // ... every ASID, global pages too
    input logic [VPN_W-1:0] TLBFlushVPN,      // ... else this page (rs1 >> 12)
    input logic [ASID_W-1:0] TLBFlushAsid,   // ... else this ASID
    input logic RefillI,                         // Walker refills the ITLB
    input logic [VPN_W-1:0] RefillVPN,
    input logic [PPN_W-1:0] RefillPPN,
    input logic [2:0] RefillLevel,               // Page level (0 = 4 KiB)
    input logic [6:0] RefillFlags,               // {G, D, A, U, X, W, R}
    input logic [ASID_W-1:0] RefillAsid,     // ASID of the walk
    input logic FaultI,                          // Held walk fault for the fetch side
    input logic FaultAccI,                       // ... is an access fault (else page fault)
    output logic ITLBMissF,                      // Fetch needs a walk
    output logic FaultClearI,                    // Drop the held walk fault

    // ── Pipeline control from hazard unit ────────────────────────────────────
    input StallD,      // Stall the pipeline (hold current state)
    input FlushD,      // Flush the pipeline (inject NOP)
    input FenceIM,     // Pause fetch while an instruction-fetch fence is in MEM
    input CPUInvalidateAll,
    output logic CPUInvalidateDone,

    // ── Outputs to decode stage ──────────────────────────────────────────────
    output logic [DATA_WIDTH-1:0] PCPlus4D,      // Next sequential PC of the IF/ID instruction
    output logic [INSTR_W-1:0] InstructionD, // Fetched (expanded) instruction
    output logic IsCompressedD,                  // IF/ID instruction is 16 bits long
    output logic FetchExcHiD,                    // ... its fetch fault hit the second parcel (tval = PC + 2)
    output logic ValidD,                         // IF/ID holds a real instruction
    output logic FetchExcD,                      // IF/ID holds a fetch page or access fault
    output exc_cause_t FetchExcCauseD,           // Cause of that fault

    // ── Outputs to previous stage ────────────────────────────────────────────
    output logic [DATA_WIDTH-1:0] PCPlus4F,       // Next sequential PC (PC + 2 or PC + 4)
    output logic [DATA_WIDTH-1:0] FetchVAddrF,    // Address of this fetch access (ITLB, walker)
    
    // ── AXI4 master interface: write address channel ─────────────────────────
    output logic [ADDR_WIDTH-1:0] MAWAddr,
    output logic [7:0]            MAWLen,
    output logic [CACHE_AXI_SIZE-1: 0]   MAWSize,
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
    output logic                 CacheHitF                     // Cache hit signal for stalling logic
);

    localparam int PA_W               = (DATA_WIDTH == 64) ? 64 : 34;   // Bare keeps the full XLEN address on RV64
    localparam int TLB_PA_W           = PPN_W + 12;                     // translated PA: 34 / 56
    localparam int PMPPA_W            = PMPADDR_W + 2;                  // PMP physical address width: 34 / 56
    localparam logic [INSTR_W-1:0] NOP = 32'h00_00_00_13;               // ADDI x0, x0, 0
    localparam int BOFF_W             = $clog2(DATA_WIDTH/8);           // byte offset bits of a cache word

    // ─── Internal wires – instruction fetch ───────────────────────────────────
    logic [DATA_WIDTH-1:0] CacheWordF;     // Word returned by the I-cache
    logic [INSTR_W-1:0] InstructionF;  // Instruction at PCF (combinational)
    logic CacheHitRawF;                    // I-cache hit for this access
    logic FetchReadF;                      // This cycle performs a fetch access
    logic PcUpperF;                        // PCF is the upper parcel of its 4-byte grain (PCF[1])
    logic BufValidF;                       // Buffered parcel is valid (cleared on every redirect)
    logic [15:0] BufParcelF;               // Upper parcel of the last accessed grain
    logic [DATA_WIDTH-1:1] BufAddrF;       // ... its address (halfword granular)
    logic [1:0] BufOpF;                    // ... its op field (Unpriv §27.2: 11 = not compressed)
    logic BufHitF;                         // The buffered parcel is the one at PCF
    logic HiFetchF;                        // Straddle with its low parcel buffered: access PCF + 2
    logic [BOFF_W-2:0] ParcelIdxF;         // Parcel of the cache word at FetchVAddrF
    logic [BOFF_W-2:0] ParcelUpIdxF;       // Upper parcel of the same grain
    logic [15:0] ParcelF;                  // Parcel at FetchVAddrF
    logic [15:0] ParcelUpF;                // Upper parcel of the accessed grain
    logic [1:0] OpF;                       // op field of ParcelF
    logic CompressedF;                     // The instruction at PCF is 16 bits long
    logic SplitF;                          // Straddle without a buffer hit: fill, then hold one cycle
    logic BufFillF;                        // Latch the upper parcel of this access
    logic [INSTR_W-1:0] ExpandedF;         // 32-bit form of ParcelF
    logic FetchExcF;                       // Fetch page or access fault
    logic FetchPageF;                      // ... is a page fault
    logic FetchPmpAllow;
    logic FetchPmaExecutable;              // PMA: memory or ROM (implies the address exists)
    logic FetchPmaExists, FetchPmaCacheable, FetchPmaWritable, FetchPmaAmoOk;
    logic unused_fetch_pma;                // fetch reads only Executable
    logic TranslateF;                      // PCF is a virtual address
    logic ITLBHit, ITLBPageFault, ITLBVAFault;
    logic [TLB_PA_W-1:0] ITLBPAddr;
    logic [PA_W-1:0] PAddrF;               // Physical fetch address

    // ─── Parcel selection (Unpriv §27.1, §1.5 instruction length) ───────────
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

    // ─── Fetch translation (ITLB) ─────────────────────────────────────────────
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
        // Kept until a redirect: every later fetch is younger and is flushed with the faulting one
        FaultClearI = FlushD;
    end

    // ─── Fetch PMP (physical address) ─────────────────────────────────────────
    pmp #(.ENTRIES(PMP_COUNT), .ADDR_W(PMPADDR_W)) FetchPmp
    (
        .PAddr(PMPPA_W'(PAddrF)),
        .ExtraGrains(2'd0),                          // one parcel: one granule
        .IsFetch(1'b1),
        .IsStore(1'b0),
        .Mode(PrivMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .Allow(FetchPmpAllow)
    );
    // ─── Fetch PMA: only memory and ROM are executable (Priv §3.6.1) ─────────
    pma #(.PA_W(PA_W), .MAP(PMA_MAP)) FetchPma
    (
        .PAddr(PAddrF),
        .Exists(FetchPmaExists),
        .Cacheable(FetchPmaCacheable),
        .Executable(FetchPmaExecutable),
        .Writable(FetchPmaWritable),
        .AmoOk(FetchPmaAmoOk)
    );
    always_comb
    begin
        unused_fetch_pma = ^{FetchPmaExists, FetchPmaCacheable, FetchPmaWritable, FetchPmaAmoOk};
        // A non-canonical PC, a walk fault or a page fault beats the PMP/PMA check of the
        // final address (Priv §12.4 / §12.3.2)
        FetchPageF = (TranslateF && ITLBVAFault) || (TranslateF && ITLBHit && ITLBPageFault) || (FaultI && !FaultAccI);
        FetchExcF  = FetchPageF ||
                     (FaultI && FaultAccI) ||
                     ((!TranslateF || ITLBHit) && (!FetchPmpAllow || !FetchPmaExecutable));
    end

    // ─── Instruction assembly and next sequential PC ─────────────────────────
    always_comb
    begin
        FetchReadF  = !FenceIM && !ITLBMissF && !FetchExcF;
        // The length is known once the parcel is read (Unpriv §1.5); otherwise the PC holds anyway
        CompressedF = !HiFetchF && FetchReadF && CacheHitRawF && (OpF != 2'b11);
        // A straddle after a redirect: this access fills the buffer, the next one completes it
        SplitF      = PcUpperF && !HiFetchF && FetchReadF && CacheHitRawF && (OpF == 2'b11);
        CacheHitF   = CacheHitRawF && !SplitF;
        // Refill only when the instruction leaves fetch or on a split fill, so a stalled hit keeps its parcel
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

    // ─── Parcel buffer ───────────────────────────────────────────────────────
    // Translation, PMP and code changes reach fetch only through flushing redirects
    // (SFENCE.VMA, CSR writes, FENCE.I), which clear the buffer (Unpriv §6.1)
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

    always_ff @(posedge clk)
    begin
        if (BufFillF)
        begin
            BufParcelF <= ParcelUpF;
            BufAddrF   <= {FetchVAddrF[DATA_WIDTH-1:2], 1'b1};
        end
    end

    // ─── fetch_stage: instruction cache ───────────────────────────────────────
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

    // ─── IF/ID pipeline register ─────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            PCPlus4D <= '0;
            InstructionD <= NOP;                // Bubble
            IsCompressedD <= 1'b0;
            ValidD <= 1'b0;
            FetchExcD <= 1'b0;
            FetchExcHiD <= 1'b0;
            FetchExcCauseD <= InstrAccessFault;
        end
        else if(FlushD)
        begin
            PCPlus4D <= '0;
            InstructionD <= NOP;                // Flush with a bubble
            IsCompressedD <= 1'b0;
            ValidD <= 1'b0;
            FetchExcD <= 1'b0;
            FetchExcHiD <= 1'b0;
        end
        else if(!StallD)
        begin
            PCPlus4D <= PCPlus4F;                // Latch next sequential PC on valid cycle
            IsCompressedD <= CompressedF;
            if (FetchExcF)
                InstructionD <= NOP;                 // A faulting fetch carries a NOP
            else
                InstructionD <= InstructionF;
            ValidD <= 1'b1;
            FetchExcD <= FetchExcF;
            FetchExcHiD <= HiFetchF && FetchExcF;    // Priv §3.1.16: tval = the faulting portion
            if (FetchPageF)
                FetchExcCauseD <= InstrPageFault;
            else
                FetchExcCauseD <= InstrAccessFault;
        end
    end

endmodule

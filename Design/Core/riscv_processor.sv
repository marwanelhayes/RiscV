import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_soc as Core and in risc_top as DUT.
module riscv_processor
#(
    parameter int   DATA_WIDTH = FINAL_DATA_WIDTH,
    parameter int   ADDR_WIDTH = FINAL_ADDR_WIDTH,
    parameter int   ALU_SUB_CONTROL_WIDTH = FINAL_ALU_SUB_CONTROL_WIDTH,
    parameter int   STAGES = FINAL_FPU_STAGES,
    parameter int   CACHE_TOTAL_LINES  = shared_pkg::CACHE_TOTAL_LINES,                          
    parameter int   CACHE_WAY          = shared_pkg::CACHE_WAY,                          
    parameter int   CACHE_LINE_WORDS   = shared_pkg::CACHE_LINE_WORDS,                           
    parameter bit   ICACHE_READ_ONLY    = shared_pkg::ICACHE_READ_ONLY,
    parameter bit   DCACHE_READ_ONLY    = shared_pkg::DCACHE_READ_ONLY,                         
    parameter int   CACHE_AXI_SIZE     = shared_pkg::CACHE_AXI_SIZE,
    parameter pma_map_t PMA_MAP        = BENCH_MAP,
    parameter logic [63:0] RESET_VECTOR = BENCH_RESET_VECTOR,
    parameter flp_t PRECISION          = FINAL_PRECISION,
    parameter int   INSTR_W        = shared_pkg::INSTR_WIDTH,
    parameter int   REG_ADDR_W     = shared_pkg::REG_ADDR_WIDTH,
    parameter int   TLB_COUNT          = TLB_ENTRIES,
    parameter int   PMP_COUNT          = PMP_ENTRIES,
    parameter int   PMPADDR_W          = PMP_ADDR_W,
    parameter int   ASID_W             = MMU_ASID_W,
    parameter int   VPN_W              = MMU_VPN_W,
    parameter int   VPN_IDX_W          = MMU_IDX_W,
    parameter int   PPN_W              = MMU_PPN_W,
    parameter int   PTE_OFF_W          = MMU_PTE_OFF_W
)
(
    input clk,
    input rst,

    input ExternalInterrupt,
    input TimerInterrupt,
    input SoftwareInterrupt,
    input SExternalInterrupt,
    input [63:0] MTime,

    output logic [ADDR_WIDTH-1:0]     MAWAddr,
    output logic [7:0]                MAWLen,
    output logic [CACHE_AXI_SIZE-1:0] MAWSize,
    output axi_burst_t                MAWBurst,
    output logic                      MAWValid,
    input  logic                      MAWReady,
    output logic [DATA_WIDTH-1:0]     MWData,
    output logic [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                      MWLast,
    output logic                      MWValid,
    input  logic                      MWReady,
    output logic                      MBReady,
    input  axi_resp_t                 MBResp,
    input  logic                      MBValid,
    output logic [ADDR_WIDTH-1:0]     MARAddr,
    output logic [7:0]                MARLen,
    output logic [CACHE_AXI_SIZE-1:0] MARSize,
    output axi_burst_t                MARBurst,
    output logic                      MARValid,
    input  logic                      MARReady,
    output logic                      MRReady,
    input  logic [DATA_WIDTH-1:0]     MRRData,
    input  axi_resp_t                 MRRResp,
    input  logic                      MRRLast,
    input  logic                      MRRValid
);

    localparam int  FLP_WIDTH          = (PRECISION == SINGLE) ? 32 : 64;

    logic [ADDR_WIDTH-1:0] IMAWAddr;
    logic [7:0]            IMAWLen;
    logic [CACHE_AXI_SIZE-1:0]   IMAWSize;
    axi_burst_t            IMAWBurst;
    logic IMAWValid;
    logic IMAWReady;
    logic [DATA_WIDTH-1:0] IMWData;
    logic [(DATA_WIDTH/8)-1:0] IMWStrb;
    logic IMWLast;
    logic IMWValid;
    logic IMWReady;
    logic IMBReady;
    axi_resp_t             IMBResp;
    logic IMBValid;
    logic [ADDR_WIDTH-1:0] IMARAddr;
    logic [7:0]            IMARLen;
    logic [CACHE_AXI_SIZE-1:0]   IMARSize;
    axi_burst_t            IMARBurst;
    logic IMARValid;
    logic IMARReady;
    logic IMRReady;
    logic [DATA_WIDTH-1:0] IMRRData;
    axi_resp_t             IMRRResp;
    logic IMRRLast;
    logic IMRRValid;
    logic [ADDR_WIDTH-1:0] DMAWAddr;
    logic [7:0]            DMAWLen;
    logic [CACHE_AXI_SIZE-1:0]   DMAWSize;
    axi_burst_t            DMAWBurst;
    logic DMAWValid;
    logic DMAWReady;
    logic [DATA_WIDTH-1:0] DMWData;
    logic [(DATA_WIDTH/8)-1:0] DMWStrb;
    logic DMWLast;
    logic DMWValid;
    logic DMWReady;
    logic DMBReady;
    axi_resp_t             DMBResp;
    logic DMBValid;
    logic [ADDR_WIDTH-1:0] DMARAddr;
    logic [7:0]            DMARLen;
    logic [CACHE_AXI_SIZE-1:0]   DMARSize;
    axi_burst_t            DMARBurst;
    logic DMARValid;
    logic DMARReady;
    logic DMRReady;
    logic [DATA_WIDTH-1:0] DMRRData;
    axi_resp_t             DMRRResp;
    logic DMRRLast;
    logic DMRRValid;

    ifid_t  IfIdD;
    idex_t  IdExE;
    exmem_t ExMemM;
    memwb_t MemWbW;

    wire [DATA_WIDTH-1:0] PCF;
    wire [DATA_WIDTH-1:0] PCPlus4F;
    wire [DATA_WIDTH-1:0] FetchVAddrF;
    wire CacheHitF;
    wire StallF;

    wire DataExcM;
    exc_cause_t DataExcCauseM;
    wire [DATA_WIDTH-1:0] DataTvalM;
    wire StallD;
    wire FlushD;
    gpr_t Rs1D;
    gpr_t Rs2D;

    wire [DATA_WIDTH-1:0] PCTargetE;
    wire [2:0] ForwardAE;
    wire [2:0] ForwardBE;
    wire StallE;
    wire FlushE;
    wire PCSrcE;
    wire FenceIStartE;
    wire WfiStallE;
    fpr_t Rs1FD;
    fpr_t Rs2FD;
    fpr_t Rs3FD;
    wire FpReadsD;
    logic    unused_bits;
    wire [2:0] Frm;
    wire FsOff;
    wire [1:0] ForwardFloatingCE;
    wire [1:0] ForwardFloatingAE;
    wire [1:0] ForwardFloatingBE;
    wire FPUBusyE;
    wire FPUDoneE;
    wire DivWaitE;

    wire FenceIBusyM;
    wire FenceIRestartM;
    wire CPUInvalidateAll;
    wire CPUInvalidateDone;
    wire StallM;
    wire FlushM;
    wire [DATA_WIDTH-1:0] CsrOutM;
    wire CacheHitM;

    wire FlushW;
    wire StallW;
    wire signed [DATA_WIDTH-1:0] ResultW;

    wire TrapTakenM;
    wire TrapPendingM;
    priv_mode_t PrivMode, DataMode;
    wire [7:0] PmpCfg [PMP_COUNT];
    wire [PMPADDR_W-1:0] PmpAddr [PMP_COUNT];
    wire [PMPADDR_W:0] PmpNapotMask [PMP_COUNT];
    wire SerializeM;
    vm_mode_t SatpMode;
    wire [ASID_W-1:0] SatpAsid;
    wire [PPN_W-1:0] SatpPpn;
    wire MStatusSUM, MStatusMXR;
    wire TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid;
    wire [VPN_W-1:0] TLBFlushVPN;
    wire [ASID_W-1:0] TLBFlushAsid;
    wire ITLBMissF, ITLBWaitF, FaultClearI;
    wire PTWBusy;
    wire RefillI, FaultI, FaultAccI;
    wire [VPN_W-1:0] RefillVPN;
    wire [PPN_W-1:0] RefillPPN;
    wire [2:0] RefillLevel;
    wire [6:0] RefillFlags;
    wire [ASID_W-1:0] RefillAsid;
    logic RestartM;
    logic [DATA_WIDTH-1:0] PCBranchSelE;
    wire TrapIsSet;
    wire [DATA_WIDTH-1:0] CsrOutPC;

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
        .PmpNapotMask(PmpNapotMask),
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
        .FenceIM(ExMemM.FenceIM),
        .CPUInvalidateAll(CPUInvalidateAll),
        .CPUInvalidateDone(CPUInvalidateDone),
        .IfIdD(IfIdD),
        .PCPlus4F(PCPlus4F),
        .FetchVAddrF(FetchVAddrF),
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

    decode_stage #(.DATA_WIDTH(DATA_WIDTH),.ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),.FLP_WIDTH(FLP_WIDTH),.REG_ADDR_W(REG_ADDR_W)) 
    Decode
    (
        .clk(clk),
        .rst(rst),
        .IfIdD(IfIdD),
        .IdExE(IdExE),
        .FlushE(FlushE),
        .StallE(StallE),
        .RegWriteW(MemWbW.RegWriteW),
        .RdW(MemWbW.RdW),
        .ResultW(ResultW),
        .Rs1D(Rs1D),
        .Rs2D(Rs2D),
        .RdFW(MemWbW.RdFW),
        .FPUOutW(MemWbW.FPUOutW),
        .FPURegWriteW(MemWbW.FPURegWriteW),
        .Frm(Frm),
        .FsOff(FsOff),
        .Rs1FD(Rs1FD),
        .Rs2FD(Rs2FD),
        .Rs3FD(Rs3FD),
        .FpReadsD(FpReadsD)
    );

    execute_stage #(.DATA_WIDTH(DATA_WIDTH),.STAGES(STAGES),.PMP_COUNT(PMP_COUNT),.PMPADDR_W(PMPADDR_W),.ASID_W(ASID_W),.PPN_W(PPN_W),.VPN_W(VPN_W)) 
    Execute
    (
        .PrivMode(PrivMode),
        .DataMode(DataMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .PmpNapotMask(PmpNapotMask),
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
        .clk(clk),
        .rst(rst),
        .IdExE(IdExE),
        .ExMemM(ExMemM),
        .DataExcM(DataExcM),
        .DataExcCauseM(DataExcCauseM),
        .DataTvalM(DataTvalM),
        .ResultW(ResultW),
        .PCSrcE(PCSrcE),
        .PCTargetE(PCTargetE),
        .ForwardAE(ForwardAE),
        .ForwardBE(ForwardBE),
        .FenceIStartE(FenceIStartE),
        .ExternalInterrupt(ExternalInterrupt),
        .TimerInterrupt(TimerInterrupt),
        .SoftwareInterrupt(SoftwareInterrupt),
        .SExternalInterrupt(SExternalInterrupt),
        .MTime(MTime),
        .WfiStallE(WfiStallE),
        .CsrOutPC(CsrOutPC),
        .TrapIsSet(TrapIsSet),
        .TrapTakenM(TrapTakenM),
        .TrapPendingM(TrapPendingM),
        .SerializeM(SerializeM),
        .StallE(StallE),
        .StallM(StallM),
        .FlushM(FlushM),
        .CsrOutM(CsrOutM),
        .FPUOutW(MemWbW.FPUOutW),
        .ForwardFloatingAE(ForwardFloatingAE),
        .ForwardFloatingBE(ForwardFloatingBE),
        .ForwardFloatingCE(ForwardFloatingCE),
        .FPUBusyE(FPUBusyE),
        .FPUDoneE(FPUDoneE),
        .DivWaitE(DivWaitE),
        .FsOff(FsOff),
        .Frm(Frm)
    );

    memory_stage #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
        .CACHE_WAY(CACHE_WAY),
        .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .CACHE_READ_ONLY(DCACHE_READ_ONLY),
        .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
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
        .PmpNapotMask(PmpNapotMask),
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
        .VAddrI(FetchVAddrF),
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
        .ExMemM(ExMemM),
        .FenceIBusyM(FenceIBusyM),
        .FenceIRestartM(FenceIRestartM),
        .CPUInvalidateAll(CPUInvalidateAll),
        .CPUInvalidateDone(CPUInvalidateDone),
        .CsrOutM(CsrOutM),
        .StallW(StallW),
        .FlushW(FlushW),
        .TrapPendingM(TrapPendingM),
        .DataExcM(DataExcM),
        .DataExcCauseM(DataExcCauseM),
        .DataTvalM(DataTvalM),
        .CacheHitM(CacheHitM),
        .MemWbW(MemWbW),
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

    // Redirects the fetch PC to the instruction after the M-stage instruction on a FENCE.I restart or serialisation, otherwise to the E-stage target.
    always_comb
    begin
        RestartM = FenceIRestartM || SerializeM;
        if (RestartM)
            PCBranchSelE = ExMemM.PCPlus4M;
        else
            PCBranchSelE = PCTargetE;
    end

    logic unused_icache_write;
    // Ties the unused instruction-cache write channels to inactive values.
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

    wb_stage #(.DATA_WIDTH(DATA_WIDTH), .RESET_VECTOR(RESET_VECTOR)) 
    WriteBack
    (
        .clk(clk),
        .rst(rst),
        .PCSrcE(PCSrcE || RestartM),
        .StallF(StallF),
        .MemWbW(MemWbW),
        .PCPlus4F(PCPlus4F),
        .PCBranchE(PCBranchSelE),
        .CsrOutPC(CsrOutPC),
        .TrapIsSet(TrapIsSet),
        .ResultW(ResultW),
        .PCF(PCF) 
    );

    hazard_unit Hazard
    (
        .Rs1E(IdExE.Rs1E),
        .Rs2E(IdExE.Rs2E),
        .RdE(IdExE.RdE),
        .Rs1D(Rs1D),
        .Rs2D(Rs2D),
        .RdM(ExMemM.RdM),
        .RdW(MemWbW.RdW),
        .ICacheHit(CacheHitF),
        .DCacheHit(CacheHitM),
        .FenceIBusyM(FenceIBusyM),
        .PTWBusy(PTWBusy),
        .ITLBWaitF(ITLBWaitF),
        .FenceIFlush(FenceIStartE || FenceIRestartM),
        .RegWriteM(ExMemM.RegWriteM),
        .RegWriteW(MemWbW.RegWriteW),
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
        .SelectorE(IdExE.SelectorE),
        .ForwardFloatingAE(ForwardFloatingAE),
        .ForwardFloatingBE(ForwardFloatingBE),
        .ForwardFloatingCE(ForwardFloatingCE),
        .RdFM(ExMemM.RdFM),
        .RdFW(MemWbW.RdFW),
        .Rs1FE(IdExE.Rs1FE),
        .Rs2FE(IdExE.Rs2FE),
        .Rs3FE(IdExE.Rs3FE),
        .RdFE(IdExE.RdFE),
        .Rs1FD(Rs1FD),
        .Rs2FD(Rs2FD),
        .Rs3FD(Rs3FD),
        .FpLoadE(IdExE.FpLoadE),
        .FpReadsD(FpReadsD),
        .FPURegWriteM(ExMemM.FPURegWriteM),
        .FPURegWriteW(MemWbW.FPURegWriteW),
        .FPUValidE(IdExE.FPUValidE || DivWaitE),
        .FPUDoneE(FPUDoneE),
        .WfiStallE(WfiStallE)
    );

    // Consumes the execute-stage outputs that only testbench taps read.
    always_comb
    begin
        unused_bits = ^{ExMemM.FpFlagsM, ExMemM.IsCompressedM};
    end

endmodule

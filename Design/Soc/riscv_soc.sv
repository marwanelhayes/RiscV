import shared_pkg::*;

// Instantiated in soc_top and soc_vtop as DUT.
module riscv_soc
#(
    parameter int DATA_WIDTH   = FINAL_DATA_WIDTH,
    parameter int ADDR_WIDTH   = SOC_ADDR_WIDTH,
    parameter int AXI_SIZE     = CACHE_AXI_SIZE,
    parameter int PCLK_DIV     = SOC_PCLK_DIV,
    parameter int   ALU_SUB_CONTROL_WIDTH = FINAL_ALU_SUB_CONTROL_WIDTH,
    parameter int   STAGES             = FINAL_FPU_STAGES,
    parameter flp_t PRECISION          = FINAL_PRECISION,
    parameter int   CACHE_LINES        = shared_pkg::CACHE_TOTAL_LINES,
    parameter int   CACHE_WAYS         = shared_pkg::CACHE_WAY,
    parameter int   CACHE_WORDS        = shared_pkg::CACHE_LINE_WORDS,
    parameter bit   IC_READ_ONLY       = shared_pkg::ICACHE_READ_ONLY,
    parameter bit   DC_READ_ONLY       = shared_pkg::DCACHE_READ_ONLY,
    parameter pma_map_t PMA_MAP        = VIRT_MAP,
    parameter logic [63:0] RESET_VECTOR = SOC_RESET_VECTOR,
    parameter int   INSTR_W            = shared_pkg::INSTR_WIDTH,
    parameter int   REG_ADDR_W         = shared_pkg::REG_ADDR_WIDTH,
    parameter int   TLB_COUNT          = TLB_ENTRIES,
    parameter int   PMP_COUNT          = PMP_ENTRIES,
    parameter int   PMPADDR_W          = PMP_ADDR_W,
    parameter int   ASID_W             = MMU_ASID_W,
    parameter int   VPN_W              = MMU_VPN_W,
    parameter int   VPN_IDX_W          = MMU_IDX_W,
    parameter int   PPN_W              = MMU_PPN_W,
    parameter int   PTE_OFF_W          = MMU_PTE_OFF_W,
    parameter logic [63:0] DRAM_BASE   = SOC_DRAM_BASE,
    parameter int   DRAM_LOG2          = SOC_DRAM_LOG2,
    parameter logic [63:0] ROM_BASE    = SOC_ROM_BASE,
    parameter int   ROM_LOG2           = SOC_ROM_LOG2,
    parameter logic [63:0] IO_BASE     = SOC_IO_BASE,
    parameter logic [63:0] IO_LIMIT    = SOC_IO_LIMIT,
    parameter logic [31:0] FINISHER_BASE = SOC_FINISHER_BASE,
    parameter logic [31:0] CLINT_BASE  = SOC_CLINT_BASE,
    parameter logic [31:0] PLIC_BASE   = SOC_PLIC_BASE,
    parameter logic [31:0] UART_BASE   = SOC_UART_BASE,
    parameter int   FINISHER_LOG2      = SOC_FINISHER_LOG2,
    parameter int   CLINT_LOG2         = SOC_CLINT_LOG2,
    parameter int   PLIC_LOG2          = SOC_PLIC_LOG2,
    parameter int   UART_LOG2          = SOC_UART_LOG2,
    parameter int   PLIC_SRCS          = PLIC_SOURCES,
    parameter int   PRIO_W             = PLIC_PRIO_W,
    parameter int   RX_DEPTH           = UART_RX_DEPTH,
    parameter int   UART_IRQ           = UART_PLIC_SOURCE
)
(
    input  logic                      clk,
    input  logic                      rst,
    input  logic                      rtc_i,

    output logic [ADDR_WIDTH-1:0]    DramAWAddr,
    output logic [7:0]               DramAWLen,
    output logic [AXI_SIZE-1:0]     DramAWSize,
    output axi_burst_t               DramAWBurst,
    output logic [2:0]               DramAWProt,
    output logic                     DramAWValid,
    input  logic                     DramAWReady,
    output logic [DATA_WIDTH-1:0]    DramWData,
    output logic [(DATA_WIDTH/8)-1:0]DramWStrb,
    output logic                     DramWLast,
    output logic                     DramWValid,
    input  logic                     DramWReady,
    output logic                     DramBReady,
    input  axi_resp_t                DramBResp,
    input  logic                     DramBValid,
    output logic [ADDR_WIDTH-1:0]    DramARAddr,
    output logic [7:0]               DramARLen,
    output logic [AXI_SIZE-1:0]     DramARSize,
    output axi_burst_t               DramARBurst,
    output logic [2:0]               DramARProt,
    output logic                     DramARValid,
    input  logic                     DramARReady,
    output logic                     DramRReady,
    input  logic [DATA_WIDTH-1:0]    DramRData,
    input  axi_resp_t                DramRResp,
    input  logic                     DramRLast,
    input  logic                     DramRValid,

    output logic [7:0]                UartTxByte,
    output logic                      UartTxValid,
    input  logic [7:0]                UartRxByte,
    input  logic                      UartRxValid,
    output logic                      SimFinish,
    output logic                      SimPass,
    output logic [15:0]               SimCode
);

    logic                    PClk;
    logic                    ARst;
    logic                    PRst;

    logic                    MTimerIrq;
    logic                    MSoftIrq;
    logic                    MExtIrq;
    logic                    SExtIrq;
    logic                    MExtIrqP;
    logic                    SExtIrqP;
    logic                    MExtIrqMeta;
    logic                    SExtIrqMeta;
    logic [63:0]             MTime;
    logic                    UartIrq;
    logic [PLIC_SRCS:1]   IrqSources;

    // Maps the UART interrupt onto its PLIC source input.
    always_comb
    begin
        IrqSources                   = '0;
        IrqSources[UART_IRQ] = UartIrq;
    end

    logic [ADDR_WIDTH-1:0]            CoreAWAddr;
    logic [7:0]                       CoreAWLen;
    logic [AXI_SIZE-1:0]              CoreAWSize;
    axi_burst_t                       CoreAWBurst;
    logic                             CoreAWValid;
    logic                             CoreAWReady;
    logic [DATA_WIDTH-1:0]            CoreWData;
    logic [(DATA_WIDTH/8)-1:0]        CoreWStrb;
    logic                             CoreWLast;
    logic                             CoreWValid;
    logic                             CoreWReady;
    logic                             CoreBReady;
    axi_resp_t                        CoreBResp;
    logic                             CoreBValid;
    logic [ADDR_WIDTH-1:0]            CoreARAddr;
    logic [7:0]                       CoreARLen;
    logic [AXI_SIZE-1:0]              CoreARSize;
    axi_burst_t                       CoreARBurst;
    logic                             CoreARValid;
    logic                             CoreARReady;
    logic                             CoreRReady;
    logic [DATA_WIDTH-1:0]            CoreRData;
    axi_resp_t                        CoreRResp;
    logic                             CoreRLast;
    logic                             CoreRValid;

    logic [ADDR_WIDTH-1:0]            RomAWAddr;
    logic [7:0]                       RomAWLen;
    logic [AXI_SIZE-1:0]              RomAWSize;
    axi_burst_t                       RomAWBurst;
    logic                             RomAWValid;
    logic                             RomAWReady;
    logic [DATA_WIDTH-1:0]            RomWData;
    logic [(DATA_WIDTH/8)-1:0]        RomWStrb;
    logic                             RomWLast;
    logic                             RomWValid;
    logic                             RomWReady;
    logic                             RomBReady;
    axi_resp_t                        RomBResp;
    logic                             RomBValid;
    logic [ADDR_WIDTH-1:0]            RomARAddr;
    logic [7:0]                       RomARLen;
    logic [AXI_SIZE-1:0]              RomARSize;
    axi_burst_t                       RomARBurst;
    logic                             RomARValid;
    logic                             RomARReady;
    logic                             RomRReady;
    logic [DATA_WIDTH-1:0]            RomRData;
    axi_resp_t                        RomRResp;
    logic                             RomRLast;
    logic                             RomRValid;
    logic [ADDR_WIDTH-1:0]            ApbAWAddr;
    logic [7:0]                       ApbAWLen;
    logic [AXI_SIZE-1:0]              ApbAWSize;
    axi_burst_t                       ApbAWBurst;
    logic                             ApbAWValid;
    logic                             ApbAWReady;
    logic [DATA_WIDTH-1:0]            ApbWData;
    logic [(DATA_WIDTH/8)-1:0]        ApbWStrb;
    logic                             ApbWLast;
    logic                             ApbWValid;
    logic                             ApbWReady;
    logic                             ApbBReady;
    axi_resp_t                        ApbBResp;
    logic                             ApbBValid;
    logic [ADDR_WIDTH-1:0]            ApbARAddr;
    logic [7:0]                       ApbARLen;
    logic [AXI_SIZE-1:0]              ApbARSize;
    axi_burst_t                       ApbARBurst;
    logic                             ApbARValid;
    logic                             ApbARReady;
    logic                             ApbRReady;
    logic [DATA_WIDTH-1:0]            ApbRData;
    axi_resp_t                        ApbRResp;
    logic                             ApbRLast;
    logic                             ApbRValid;

    logic [ADDR_WIDTH-1:0]            ClintAWAddr;
    logic [7:0]                       ClintAWLen;
    logic [AXI_SIZE-1:0]              ClintAWSize;
    axi_burst_t                       ClintAWBurst;
    logic                             ClintAWValid;
    logic                             ClintAWReady;
    logic [DATA_WIDTH-1:0]            ClintWData;
    logic [(DATA_WIDTH/8)-1:0]        ClintWStrb;
    logic                             ClintWLast;
    logic                             ClintWValid;
    logic                             ClintWReady;
    logic                             ClintBReady;
    axi_resp_t                        ClintBResp;
    logic                             ClintBValid;
    logic [ADDR_WIDTH-1:0]            ClintARAddr;
    logic [7:0]                       ClintARLen;
    logic [AXI_SIZE-1:0]              ClintARSize;
    axi_burst_t                       ClintARBurst;
    logic                             ClintARValid;
    logic                             ClintARReady;
    logic                             ClintRReady;
    logic [DATA_WIDTH-1:0]            ClintRData;
    axi_resp_t                        ClintRResp;
    logic                             ClintRLast;
    logic                             ClintRValid;

    logic [PLIC_LOG2-1:0]     PAddr;
    logic                     PWrite;
    logic [31:0]              PWData;
    logic [3:0]               PStrb;
    logic                     PEnable;
    logic                     PSplit;
    logic                     PSelFinisher;
    logic [31:0]              PRDataFinisher;
    logic                     PReadyFinisher;
    logic                     PSlvErrFinisher;
    logic                     PSelPlic;
    logic [31:0]              PRDataPlic;
    logic                     PReadyPlic;
    logic                     PSlvErrPlic;
    logic                     PSelUart;
    logic [31:0]              PRDataUart;
    logic                     PReadyUart;
    logic                     PSlvErrUart;

    logic [CLINT_LOG2-1:0]    CPAddr;
    logic                     CPWrite;
    logic [31:0]              CPWData;
    logic [3:0]               CPStrb;
    logic                     CPEnable;
    logic                     CPSplit;
    logic                     CPSelClint;
    logic [31:0]              CPRDataClint;
    logic                     CPReadyClint;
    logic                     CPSlvErrClint;

    rcc #(.PCLK_DIV(PCLK_DIV)) Rcc
    (
        .clk(clk),
        .rst(rst),
        .PClk(PClk),
        .ARst(ARst),
        .PRst(PRst)
    );

    riscv_processor #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .ALU_SUB_CONTROL_WIDTH(ALU_SUB_CONTROL_WIDTH),
        .STAGES(STAGES),
        .CACHE_TOTAL_LINES(CACHE_LINES),
        .CACHE_WAY(CACHE_WAYS),
        .CACHE_LINE_WORDS(CACHE_WORDS),
        .ICACHE_READ_ONLY(IC_READ_ONLY),
        .DCACHE_READ_ONLY(DC_READ_ONLY),
        .CACHE_AXI_SIZE(AXI_SIZE),
        .PMA_MAP(PMA_MAP),
        .RESET_VECTOR(RESET_VECTOR),
        .PRECISION(PRECISION),
        .INSTR_W(INSTR_W),
        .REG_ADDR_W(REG_ADDR_W),
        .TLB_COUNT(TLB_COUNT),
        .PMP_COUNT(PMP_COUNT),
        .PMPADDR_W(PMPADDR_W),
        .ASID_W(ASID_W),
        .VPN_W(VPN_W),
        .VPN_IDX_W(VPN_IDX_W),
        .PPN_W(PPN_W),
        .PTE_OFF_W(PTE_OFF_W)
    )
    Core
    (
        .clk(clk),
        .rst(ARst),
        .ExternalInterrupt(MExtIrq),
        .TimerInterrupt(MTimerIrq),
        .SoftwareInterrupt(MSoftIrq),
        .SExternalInterrupt(SExtIrq),
        .MTime(MTime),
        .MAWAddr(CoreAWAddr),
        .MAWLen(CoreAWLen),
        .MAWSize(CoreAWSize),
        .MAWBurst(CoreAWBurst),
        .MAWValid(CoreAWValid),
        .MAWReady(CoreAWReady),
        .MWData(CoreWData),
        .MWStrb(CoreWStrb),
        .MWLast(CoreWLast),
        .MWValid(CoreWValid),
        .MWReady(CoreWReady),
        .MBReady(CoreBReady),
        .MBResp(CoreBResp),
        .MBValid(CoreBValid),
        .MARAddr(CoreARAddr),
        .MARLen(CoreARLen),
        .MARSize(CoreARSize),
        .MARBurst(CoreARBurst),
        .MARValid(CoreARValid),
        .MARReady(CoreARReady),
        .MRReady(CoreRReady),
        .MRRData(CoreRData),
        .MRRResp(CoreRResp),
        .MRRLast(CoreRLast),
        .MRRValid(CoreRValid)
    );

    axi_decoder #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_SIZE(AXI_SIZE),
        .CLINT_BASE(64'(CLINT_BASE)),
        .CLINT_LOG2(CLINT_LOG2),
        .IO_BASE(IO_BASE),
        .IO_LIMIT(IO_LIMIT),
        .ROM_BASE(ROM_BASE),
        .ROM_LOG2(ROM_LOG2),
        .DRAM_BASE(DRAM_BASE),
        .DRAM_LOG2(DRAM_LOG2)
    ) Decoder
    (
        .clk(clk),
        .rst(ARst),
        .MAWAddr(CoreAWAddr),
        .MAWLen(CoreAWLen),
        .MAWSize(CoreAWSize),
        .MAWBurst(CoreAWBurst),
        .MAWValid(CoreAWValid),
        .MAWReady(CoreAWReady),
        .MWData(CoreWData),
        .MWStrb(CoreWStrb),
        .MWLast(CoreWLast),
        .MWValid(CoreWValid),
        .MWReady(CoreWReady),
        .MBReady(CoreBReady),
        .MBResp(CoreBResp),
        .MBValid(CoreBValid),
        .MARAddr(CoreARAddr),
        .MARLen(CoreARLen),
        .MARSize(CoreARSize),
        .MARBurst(CoreARBurst),
        .MARValid(CoreARValid),
        .MARReady(CoreARReady),
        .MRReady(CoreRReady),
        .MRRData(CoreRData),
        .MRRResp(CoreRResp),
        .MRRLast(CoreRLast),
        .MRRValid(CoreRValid),
        .DramAWAddr(DramAWAddr),
        .DramAWLen(DramAWLen),
        .DramAWSize(DramAWSize),
        .DramAWBurst(DramAWBurst),
        .DramAWValid(DramAWValid),
        .DramAWReady(DramAWReady),
        .DramWData(DramWData),
        .DramWStrb(DramWStrb),
        .DramWLast(DramWLast),
        .DramWValid(DramWValid),
        .DramWReady(DramWReady),
        .DramBReady(DramBReady),
        .DramBResp(DramBResp),
        .DramBValid(DramBValid),
        .DramARAddr(DramARAddr),
        .DramARLen(DramARLen),
        .DramARSize(DramARSize),
        .DramARBurst(DramARBurst),
        .DramARValid(DramARValid),
        .DramARReady(DramARReady),
        .DramRReady(DramRReady),
        .DramRData(DramRData),
        .DramRResp(DramRResp),
        .DramRLast(DramRLast),
        .DramRValid(DramRValid),
        .RomAWAddr(RomAWAddr),
        .RomAWLen(RomAWLen),
        .RomAWSize(RomAWSize),
        .RomAWBurst(RomAWBurst),
        .RomAWValid(RomAWValid),
        .RomAWReady(RomAWReady),
        .RomWData(RomWData),
        .RomWStrb(RomWStrb),
        .RomWLast(RomWLast),
        .RomWValid(RomWValid),
        .RomWReady(RomWReady),
        .RomBReady(RomBReady),
        .RomBResp(RomBResp),
        .RomBValid(RomBValid),
        .RomARAddr(RomARAddr),
        .RomARLen(RomARLen),
        .RomARSize(RomARSize),
        .RomARBurst(RomARBurst),
        .RomARValid(RomARValid),
        .RomARReady(RomARReady),
        .RomRReady(RomRReady),
        .RomRData(RomRData),
        .RomRResp(RomRResp),
        .RomRLast(RomRLast),
        .RomRValid(RomRValid),
        .ApbAWAddr(ApbAWAddr),
        .ApbAWLen(ApbAWLen),
        .ApbAWSize(ApbAWSize),
        .ApbAWBurst(ApbAWBurst),
        .ApbAWValid(ApbAWValid),
        .ApbAWReady(ApbAWReady),
        .ApbWData(ApbWData),
        .ApbWStrb(ApbWStrb),
        .ApbWLast(ApbWLast),
        .ApbWValid(ApbWValid),
        .ApbWReady(ApbWReady),
        .ApbBReady(ApbBReady),
        .ApbBResp(ApbBResp),
        .ApbBValid(ApbBValid),
        .ApbARAddr(ApbARAddr),
        .ApbARLen(ApbARLen),
        .ApbARSize(ApbARSize),
        .ApbARBurst(ApbARBurst),
        .ApbARValid(ApbARValid),
        .ApbARReady(ApbARReady),
        .ApbRReady(ApbRReady),
        .ApbRData(ApbRData),
        .ApbRResp(ApbRResp),
        .ApbRLast(ApbRLast),
        .ApbRValid(ApbRValid),
        .ClintAWAddr(ClintAWAddr),
        .ClintAWLen(ClintAWLen),
        .ClintAWSize(ClintAWSize),
        .ClintAWBurst(ClintAWBurst),
        .ClintAWValid(ClintAWValid),
        .ClintAWReady(ClintAWReady),
        .ClintWData(ClintWData),
        .ClintWStrb(ClintWStrb),
        .ClintWLast(ClintWLast),
        .ClintWValid(ClintWValid),
        .ClintWReady(ClintWReady),
        .ClintBReady(ClintBReady),
        .ClintBResp(ClintBResp),
        .ClintBValid(ClintBValid),
        .ClintARAddr(ClintARAddr),
        .ClintARLen(ClintARLen),
        .ClintARSize(ClintARSize),
        .ClintARBurst(ClintARBurst),
        .ClintARValid(ClintARValid),
        .ClintARReady(ClintARReady),
        .ClintRReady(ClintRReady),
        .ClintRData(ClintRData),
        .ClintRResp(ClintRResp),
        .ClintRLast(ClintRLast),
        .ClintRValid(ClintRValid)
    );

    boot_rom #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_SIZE(AXI_SIZE), .ROM_LOG2(ROM_LOG2)) Rom
    (
        .clk(clk),
        .rst(ARst),
        .MAWAddr(RomAWAddr),
        .MAWLen(RomAWLen),
        .MAWSize(RomAWSize),
        .MAWBurst(RomAWBurst),
        .MAWValid(RomAWValid),
        .MAWReady(RomAWReady),
        .MWData(RomWData),
        .MWStrb(RomWStrb),
        .MWLast(RomWLast),
        .MWValid(RomWValid),
        .MWReady(RomWReady),
        .MBReady(RomBReady),
        .MBResp(RomBResp),
        .MBValid(RomBValid),
        .MARAddr(RomARAddr),
        .MARLen(RomARLen),
        .MARSize(RomARSize),
        .MARBurst(RomARBurst),
        .MARValid(RomARValid),
        .MARReady(RomARReady),
        .MRReady(RomRReady),
        .MRRData(RomRData),
        .MRRResp(RomRResp),
        .MRRLast(RomRLast),
        .MRRValid(RomRValid)
    );

    axi_apb_bridge #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_SIZE(AXI_SIZE),
        .OFF_W(PLIC_LOG2),
        .NDEV(3),
        .DEV_BASE({UART_BASE, PLIC_BASE, FINISHER_BASE}),
        .DEV_LOG2({8'(UART_LOG2), 8'(PLIC_LOG2), 8'(FINISHER_LOG2)})
    ) ApbBridge
    (
        .clk(clk),
        .rst(ARst),
        .PClk(PClk),
        .PRst(PRst),
        .MAWAddr(ApbAWAddr),
        .MAWLen(ApbAWLen),
        .MAWSize(ApbAWSize),
        .MAWBurst(ApbAWBurst),
        .MAWValid(ApbAWValid),
        .MAWReady(ApbAWReady),
        .MWData(ApbWData),
        .MWStrb(ApbWStrb),
        .MWLast(ApbWLast),
        .MWValid(ApbWValid),
        .MWReady(ApbWReady),
        .MBReady(ApbBReady),
        .MBResp(ApbBResp),
        .MBValid(ApbBValid),
        .MARAddr(ApbARAddr),
        .MARLen(ApbARLen),
        .MARSize(ApbARSize),
        .MARBurst(ApbARBurst),
        .MARValid(ApbARValid),
        .MARReady(ApbARReady),
        .MRReady(ApbRReady),
        .MRRData(ApbRData),
        .MRRResp(ApbRResp),
        .MRRLast(ApbRLast),
        .MRRValid(ApbRValid),
        .PAddr(PAddr),
        .PWrite(PWrite),
        .PWData(PWData),
        .PStrb(PStrb),
        .PEnable(PEnable),
        .PSplit(PSplit),
        .PSel({PSelUart, PSelPlic, PSelFinisher}),
        .PRData({PRDataUart, PRDataPlic, PRDataFinisher}),
        .PReady({PReadyUart, PReadyPlic, PReadyFinisher}),
        .PSlvErr({PSlvErrUart, PSlvErrPlic, PSlvErrFinisher})
    );

    axi_apb_bridge #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_SIZE(AXI_SIZE),
        .OFF_W(CLINT_LOG2),
        .NDEV(1),
        .DEV_BASE(CLINT_BASE),
        .DEV_LOG2(8'(CLINT_LOG2))
    ) ClintBridge
    (
        .clk(clk),
        .rst(ARst),
        .PClk(clk),
        .PRst(ARst),
        .MAWAddr(ClintAWAddr),
        .MAWLen(ClintAWLen),
        .MAWSize(ClintAWSize),
        .MAWBurst(ClintAWBurst),
        .MAWValid(ClintAWValid),
        .MAWReady(ClintAWReady),
        .MWData(ClintWData),
        .MWStrb(ClintWStrb),
        .MWLast(ClintWLast),
        .MWValid(ClintWValid),
        .MWReady(ClintWReady),
        .MBReady(ClintBReady),
        .MBResp(ClintBResp),
        .MBValid(ClintBValid),
        .MARAddr(ClintARAddr),
        .MARLen(ClintARLen),
        .MARSize(ClintARSize),
        .MARBurst(ClintARBurst),
        .MARValid(ClintARValid),
        .MARReady(ClintARReady),
        .MRReady(ClintRReady),
        .MRRData(ClintRData),
        .MRRResp(ClintRResp),
        .MRRLast(ClintRLast),
        .MRRValid(ClintRValid),
        .PAddr(CPAddr),
        .PWrite(CPWrite),
        .PWData(CPWData),
        .PStrb(CPStrb),
        .PEnable(CPEnable),
        .PSplit(CPSplit),
        .PSel(CPSelClint),
        .PRData(CPRDataClint),
        .PReady(CPReadyClint),
        .PSlvErr(CPSlvErrClint)
    );

    sim_finisher #(.OFF_W(FINISHER_LOG2)) Finisher
    (
        .clk(PClk),
        .rst(PRst),
        .PSel(PSelFinisher),
        .PEnable(PEnable),
        .PWrite(PWrite),
        .PAddr(PAddr[FINISHER_LOG2-1:0]),
        .PWData(PWData),
        .PStrb(PStrb),
        .PRData(PRDataFinisher),
        .PReady(PReadyFinisher),
        .PSlvErr(PSlvErrFinisher),
        .SimFinish(SimFinish),
        .SimPass(SimPass),
        .SimCode(SimCode)
    );

    clint Clint
    (
        .clk(clk),
        .rst(ARst),
        .rtc_i(rtc_i),
        .PSel(CPSelClint),
        .PEnable(CPEnable),
        .PSplit(CPSplit),
        .PWrite(CPWrite),
        .PAddr(CPAddr),
        .PWData(CPWData),
        .PStrb(CPStrb),
        .PRData(CPRDataClint),
        .PReady(CPReadyClint),
        .PSlvErr(CPSlvErrClint),
        .MTimerIrq(MTimerIrq),
        .MSoftIrq(MSoftIrq),
        .MTime(MTime)
    );

    plic #(.SOURCES(PLIC_SRCS), .PRIO_W(PRIO_W), .OFF_W(PLIC_LOG2)) Plic
    (
        .clk(PClk),
        .rst(PRst),
        .PSel(PSelPlic),
        .PEnable(PEnable),
        .PWrite(PWrite),
        .PAddr(PAddr[PLIC_LOG2-1:0]),
        .PWData(PWData),
        .PStrb(PStrb),
        .PRData(PRDataPlic),
        .PReady(PReadyPlic),
        .PSlvErr(PSlvErrPlic),
        .IrqSources(IrqSources),
        .MExtIrq(MExtIrqP),
        .SExtIrq(SExtIrqP)
    );

    uart_16550 #(.OFF_W(UART_LOG2), .RX_DEPTH(RX_DEPTH)) Uart
    (
        .clk(PClk),
        .rst(PRst),
        .PSel(PSelUart),
        .PEnable(PEnable),
        .PWrite(PWrite),
        .PAddr(PAddr[UART_LOG2-1:0]),
        .PWData(PWData),
        .PStrb(PStrb),
        .PRData(PRDataUart),
        .PReady(PReadyUart),
        .PSlvErr(PSlvErrUart),
        .TxByte(UartTxByte),
        .TxValid(UartTxValid),
        .RxByte(UartRxByte),
        .RxValid(UartRxValid),
        .Irq(UartIrq)
    );

    // Synchronizes the PLIC external interrupt levels from PCLK to ACLK through two flops.
    always_ff @(posedge clk or negedge ARst)
    begin
        if (!ARst)
        begin
            MExtIrqMeta <= 1'b0;
            MExtIrq     <= 1'b0;
            SExtIrqMeta <= 1'b0;
            SExtIrq     <= 1'b0;
        end
        else
        begin
            MExtIrqMeta <= MExtIrqP;
            MExtIrq     <= MExtIrqMeta;
            SExtIrqMeta <= SExtIrqP;
            SExtIrq     <= SExtIrqMeta;
        end
    end

    // Marks every DRAM access as an unprivileged, secure data access.
    always_comb
    begin
        DramAWProt = 3'b000;
        DramARProt = 3'b000;
    end

    logic unused_bits;

    // Ties the unused address and split bits into a dummy signal.
    always_comb
    begin
        unused_bits = ^{PAddr[PLIC_LOG2-1:FINISHER_LOG2], PSplit};
    end

endmodule

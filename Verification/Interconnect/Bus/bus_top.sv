// Used by the bus bench as its simulation top module.
module bus_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import bus_test_pkg::*;
    import shared_pkg::*;

    bit   clk;
    bit   PClk;
    logic PRst;
    logic PRstMeta;
    bit   CClk;
    logic CRst;
    logic CRstMeta;
    logic CRstSel;
    bit   ClintAsync;

    int unsigned AclkNs     = CLK_PERIOD;
    int unsigned PclkNs     = 37;
    int unsigned PclkPhase  = 3;
    int unsigned ClintNs    = 0;
    int unsigned ClintPhase = 7;

    bus_interface intf (clk, PClk, CClk);
    clock_interface clk_intf (clk);
    axi_agent_interface axi_intf (clk, clk_intf.rst);
    apb_interface finisher_apb (PClk, PRst), clint_apb (CClk, CRstSel), plic_apb (PClk, PRst), uart_apb (PClk, PRst);

    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) dram_dec (clk), dram_tgt (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) rom_dec (clk), rom_tgt (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) apb_dec (clk), apb_tgt (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) clint_dec (clk), clint_tgt (clk);

    logic [25:0] PAddr;
    logic        PWrite;
    logic [31:0] PWData;
    logic [3:0]  PStrb;
    logic        PEnable, PSplit;
    logic        PSelFinisher, PSelPlic, PSelUart;
    logic [31:0] PRDataFinisher, PRDataPlic, PRDataUart;
    logic        PReadyFinisher, PReadyPlic, PReadyUart;
    logic        PSlvErrFinisher, PSlvErrPlic, PSlvErrUart;

    logic [15:0] CPAddr;
    logic        CPWrite;
    logic [31:0] CPWData;
    logic [3:0]  CPStrb;
    logic        CPEnable, CPSplit;
    logic        PSelClint;
    logic [31:0] PRDataClint;
    logic        PReadyClint;
    logic        PSlvErrClint;

    assign intf.rst = clk_intf.rst;
    assign intf.MAWAddr = axi_intf.MAWAddr;
    assign intf.MAWLen = axi_intf.MAWLen;
    assign intf.MAWSize = axi_intf.MAWSize;
    assign intf.MAWBurst = axi_intf.MAWBurst;
    assign intf.MAWValid = axi_intf.MAWValid;
    assign intf.MWData = axi_intf.MWData;
    assign intf.MWStrb = axi_intf.MWStrb;
    assign intf.MWLast = axi_intf.MWLast;
    assign intf.MWValid = axi_intf.MWValid;
    assign intf.MBReady = axi_intf.MBReady;
    assign intf.MARAddr = axi_intf.MARAddr;
    assign intf.MARLen = axi_intf.MARLen;
    assign intf.MARSize = axi_intf.MARSize;
    assign intf.MARBurst = axi_intf.MARBurst;
    assign intf.MARValid = axi_intf.MARValid;
    assign intf.MRReady = axi_intf.MRReady;
    assign axi_intf.MAWReady = intf.MAWReady;
    assign axi_intf.MWReady = intf.MWReady;
    assign axi_intf.MBResp = intf.MBResp;
    assign axi_intf.MBValid = intf.MBValid;
    assign axi_intf.MARReady = intf.MARReady;
    assign axi_intf.MRRData = intf.MRRData;
    assign axi_intf.MRRResp = intf.MRRResp;
    assign axi_intf.MRRLast = intf.MRRLast;
    assign axi_intf.MRRValid = intf.MRRValid;

    assign finisher_apb.PSel = PSelFinisher;
    assign finisher_apb.PEnable = PEnable;
    assign finisher_apb.PWrite = PWrite;
    assign finisher_apb.PAddr = 32'(PAddr);
    assign finisher_apb.PWData = PWData;
    assign finisher_apb.PStrb = PStrb;
    assign finisher_apb.PAUser = PSplit;
    assign finisher_apb.PRData = PRDataFinisher;
    assign finisher_apb.PReady = PReadyFinisher;
    assign finisher_apb.PSlvErr = PSlvErrFinisher;
    assign clint_apb.PSel = PSelClint;
    assign clint_apb.PEnable = CPEnable;
    assign clint_apb.PWrite = CPWrite;
    assign clint_apb.PAddr = 32'(CPAddr);
    assign clint_apb.PWData = CPWData;
    assign clint_apb.PStrb = CPStrb;
    assign clint_apb.PAUser = CPSplit;
    assign clint_apb.PRData = PRDataClint;
    assign clint_apb.PReady = PReadyClint;
    assign clint_apb.PSlvErr = PSlvErrClint;
    assign plic_apb.PSel = PSelPlic;
    assign plic_apb.PEnable = PEnable;
    assign plic_apb.PWrite = PWrite;
    assign plic_apb.PAddr = 32'(PAddr);
    assign plic_apb.PWData = PWData;
    assign plic_apb.PStrb = PStrb;
    assign plic_apb.PAUser = PSplit;
    assign plic_apb.PRData = PRDataPlic;
    assign plic_apb.PReady = PReadyPlic;
    assign plic_apb.PSlvErr = PSlvErrPlic;
    assign uart_apb.PSel = PSelUart;
    assign uart_apb.PEnable = PEnable;
    assign uart_apb.PWrite = PWrite;
    assign uart_apb.PAddr = 32'(PAddr);
    assign uart_apb.PWData = PWData;
    assign uart_apb.PStrb = PStrb;
    assign uart_apb.PAUser = PSplit;
    assign uart_apb.PRData = PRDataUart;
    assign uart_apb.PReady = PReadyUart;
    assign uart_apb.PSlvErr = PSlvErrUart;

    localparam int CB_AW = SOC_ADDR_WIDTH;
    localparam int CB_DW = FINAL_DATA_WIDTH;

    logic                       CbProbe = 1'b0;
    logic [CB_AW-1:0]           PrAWAddr, PrARAddr, CbAWAddr, CbARAddr;
    logic [7:0]                 PrAWLen, PrARLen, CbAWLen, CbARLen;
    logic [CACHE_AXI_SIZE-1:0]  PrAWSize, PrARSize, CbAWSize, CbARSize;
    axi_burst_t                 PrAWBurst, PrARBurst, CbAWBurst, CbARBurst;
    logic                       PrAWValid, PrARValid, PrWValid, PrWLast, PrBReady, PrRReady;
    logic                       CbAWValid, CbARValid, CbWValid, CbWLast, CbBReady, CbRReady;
    logic [CB_DW-1:0]           PrWData, CbWData;
    logic [CB_DW/8-1:0]         PrWStrb, CbWStrb;
    int unsigned                CbPselCnt = 0;

    axi_decoder #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .CLINT_BASE(64'(SOC_CLINT_BASE)), .CLINT_LOG2(SOC_CLINT_LOG2), .IO_BASE(SOC_IO_BASE), .IO_LIMIT(SOC_IO_LIMIT), .ROM_BASE(SOC_ROM_BASE), .ROM_LOG2(SOC_ROM_LOG2),
        .DRAM_BASE(SOC_DRAM_BASE), .DRAM_LOG2(SOC_DRAM_LOG2)) DUT
    (
        .clk(clk),
        .rst(intf.rst),
        .MAWAddr(intf.MAWAddr),
        .MAWLen(intf.MAWLen),
        .MAWSize(intf.MAWSize),
        .MAWBurst(intf.MAWBurst),
        .MAWValid(intf.MAWValid),
        .MAWReady(intf.MAWReady),
        .MWData(intf.MWData),
        .MWStrb(intf.MWStrb),
        .MWLast(intf.MWLast),
        .MWValid(intf.MWValid),
        .MWReady(intf.MWReady),
        .MBReady(intf.MBReady),
        .MBResp(intf.MBResp),
        .MBValid(intf.MBValid),
        .MARAddr(intf.MARAddr),
        .MARLen(intf.MARLen),
        .MARSize(intf.MARSize),
        .MARBurst(intf.MARBurst),
        .MARValid(intf.MARValid),
        .MARReady(intf.MARReady),
        .MRReady(intf.MRReady),
        .MRRData(intf.MRRData),
        .MRRResp(intf.MRRResp),
        .MRRLast(intf.MRRLast),
        .MRRValid(intf.MRRValid),
        .DramAWAddr(dram_dec.MAWAddr),
        .DramAWLen(dram_dec.MAWLen),
        .DramAWSize(dram_dec.MAWSize),
        .DramAWBurst(dram_dec.MAWBurst),
        .DramAWValid(dram_dec.MAWValid),
        .DramAWReady(dram_dec.MAWReady),
        .DramWData(dram_dec.MWData),
        .DramWStrb(dram_dec.MWStrb),
        .DramWLast(dram_dec.MWLast),
        .DramWValid(dram_dec.MWValid),
        .DramWReady(dram_dec.MWReady),
        .DramBReady(dram_dec.MBReady),
        .DramBResp(dram_dec.MBResp),
        .DramBValid(dram_dec.MBValid),
        .DramARAddr(dram_dec.MARAddr),
        .DramARLen(dram_dec.MARLen),
        .DramARSize(dram_dec.MARSize),
        .DramARBurst(dram_dec.MARBurst),
        .DramARValid(dram_dec.MARValid),
        .DramARReady(dram_dec.MARReady),
        .DramRReady(dram_dec.MRReady),
        .DramRData(dram_dec.MRRData),
        .DramRResp(dram_dec.MRRResp),
        .DramRLast(dram_dec.MRRLast),
        .DramRValid(dram_dec.MRRValid),
        .RomAWAddr(rom_dec.MAWAddr),
        .RomAWLen(rom_dec.MAWLen),
        .RomAWSize(rom_dec.MAWSize),
        .RomAWBurst(rom_dec.MAWBurst),
        .RomAWValid(rom_dec.MAWValid),
        .RomAWReady(rom_dec.MAWReady),
        .RomWData(rom_dec.MWData),
        .RomWStrb(rom_dec.MWStrb),
        .RomWLast(rom_dec.MWLast),
        .RomWValid(rom_dec.MWValid),
        .RomWReady(rom_dec.MWReady),
        .RomBReady(rom_dec.MBReady),
        .RomBResp(rom_dec.MBResp),
        .RomBValid(rom_dec.MBValid),
        .RomARAddr(rom_dec.MARAddr),
        .RomARLen(rom_dec.MARLen),
        .RomARSize(rom_dec.MARSize),
        .RomARBurst(rom_dec.MARBurst),
        .RomARValid(rom_dec.MARValid),
        .RomARReady(rom_dec.MARReady),
        .RomRReady(rom_dec.MRReady),
        .RomRData(rom_dec.MRRData),
        .RomRResp(rom_dec.MRRResp),
        .RomRLast(rom_dec.MRRLast),
        .RomRValid(rom_dec.MRRValid),
        .ApbAWAddr(apb_dec.MAWAddr),
        .ApbAWLen(apb_dec.MAWLen),
        .ApbAWSize(apb_dec.MAWSize),
        .ApbAWBurst(apb_dec.MAWBurst),
        .ApbAWValid(apb_dec.MAWValid),
        .ApbAWReady(apb_dec.MAWReady),
        .ApbWData(apb_dec.MWData),
        .ApbWStrb(apb_dec.MWStrb),
        .ApbWLast(apb_dec.MWLast),
        .ApbWValid(apb_dec.MWValid),
        .ApbWReady(apb_dec.MWReady),
        .ApbBReady(apb_dec.MBReady),
        .ApbBResp(apb_dec.MBResp),
        .ApbBValid(apb_dec.MBValid),
        .ApbARAddr(apb_dec.MARAddr),
        .ApbARLen(apb_dec.MARLen),
        .ApbARSize(apb_dec.MARSize),
        .ApbARBurst(apb_dec.MARBurst),
        .ApbARValid(apb_dec.MARValid),
        .ApbARReady(apb_dec.MARReady),
        .ApbRReady(apb_dec.MRReady),
        .ApbRData(apb_dec.MRRData),
        .ApbRResp(apb_dec.MRRResp),
        .ApbRLast(apb_dec.MRRLast),
        .ApbRValid(apb_dec.MRRValid),
        .ClintAWAddr(clint_dec.MAWAddr),
        .ClintAWLen(clint_dec.MAWLen),
        .ClintAWSize(clint_dec.MAWSize),
        .ClintAWBurst(clint_dec.MAWBurst),
        .ClintAWValid(clint_dec.MAWValid),
        .ClintAWReady(clint_dec.MAWReady),
        .ClintWData(clint_dec.MWData),
        .ClintWStrb(clint_dec.MWStrb),
        .ClintWLast(clint_dec.MWLast),
        .ClintWValid(clint_dec.MWValid),
        .ClintWReady(clint_dec.MWReady),
        .ClintBReady(clint_dec.MBReady),
        .ClintBResp(clint_dec.MBResp),
        .ClintBValid(clint_dec.MBValid),
        .ClintARAddr(clint_dec.MARAddr),
        .ClintARLen(clint_dec.MARLen),
        .ClintARSize(clint_dec.MARSize),
        .ClintARBurst(clint_dec.MARBurst),
        .ClintARValid(clint_dec.MARValid),
        .ClintARReady(clint_dec.MARReady),
        .ClintRReady(clint_dec.MRReady),
        .ClintRData(clint_dec.MRRData),
        .ClintRResp(clint_dec.MRRResp),
        .ClintRLast(clint_dec.MRRLast),
        .ClintRValid(clint_dec.MRRValid)
    );

    axi_random_stall #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) DramStalls
    (
        .clk(clk),
        .m_MAWAddr(dram_dec.MAWAddr), .s_MAWAddr(dram_tgt.MAWAddr),
        .m_MAWLen(dram_dec.MAWLen), .s_MAWLen(dram_tgt.MAWLen),
        .m_MAWSize(dram_dec.MAWSize), .s_MAWSize(dram_tgt.MAWSize),
        .m_MAWBurst(dram_dec.MAWBurst), .s_MAWBurst(dram_tgt.MAWBurst),
        .m_MAWValid(dram_dec.MAWValid), .s_MAWValid(dram_tgt.MAWValid),
        .m_MAWReady(dram_dec.MAWReady), .s_MAWReady(dram_tgt.MAWReady),
        .m_MWData(dram_dec.MWData), .s_MWData(dram_tgt.MWData),
        .m_MWStrb(dram_dec.MWStrb), .s_MWStrb(dram_tgt.MWStrb),
        .m_MWLast(dram_dec.MWLast), .s_MWLast(dram_tgt.MWLast),
        .m_MWValid(dram_dec.MWValid), .s_MWValid(dram_tgt.MWValid),
        .m_MWReady(dram_dec.MWReady), .s_MWReady(dram_tgt.MWReady),
        .m_MBReady(dram_dec.MBReady), .s_MBReady(dram_tgt.MBReady),
        .m_MBResp(dram_dec.MBResp), .s_MBResp(dram_tgt.MBResp),
        .m_MBValid(dram_dec.MBValid), .s_MBValid(dram_tgt.MBValid),
        .m_MARAddr(dram_dec.MARAddr), .s_MARAddr(dram_tgt.MARAddr),
        .m_MARLen(dram_dec.MARLen), .s_MARLen(dram_tgt.MARLen),
        .m_MARSize(dram_dec.MARSize), .s_MARSize(dram_tgt.MARSize),
        .m_MARBurst(dram_dec.MARBurst), .s_MARBurst(dram_tgt.MARBurst),
        .m_MARValid(dram_dec.MARValid), .s_MARValid(dram_tgt.MARValid),
        .m_MARReady(dram_dec.MARReady), .s_MARReady(dram_tgt.MARReady),
        .m_MRReady(dram_dec.MRReady), .s_MRReady(dram_tgt.MRReady),
        .m_MRRData(dram_dec.MRRData), .s_MRRData(dram_tgt.MRRData),
        .m_MRRResp(dram_dec.MRRResp), .s_MRRResp(dram_tgt.MRRResp),
        .m_MRRLast(dram_dec.MRRLast), .s_MRRLast(dram_tgt.MRRLast),
        .m_MRRValid(dram_dec.MRRValid), .s_MRRValid(dram_tgt.MRRValid)
    );

    axi_random_stall #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) RomStalls
    (
        .clk(clk),
        .m_MAWAddr(rom_dec.MAWAddr), .s_MAWAddr(rom_tgt.MAWAddr),
        .m_MAWLen(rom_dec.MAWLen), .s_MAWLen(rom_tgt.MAWLen),
        .m_MAWSize(rom_dec.MAWSize), .s_MAWSize(rom_tgt.MAWSize),
        .m_MAWBurst(rom_dec.MAWBurst), .s_MAWBurst(rom_tgt.MAWBurst),
        .m_MAWValid(rom_dec.MAWValid), .s_MAWValid(rom_tgt.MAWValid),
        .m_MAWReady(rom_dec.MAWReady), .s_MAWReady(rom_tgt.MAWReady),
        .m_MWData(rom_dec.MWData), .s_MWData(rom_tgt.MWData),
        .m_MWStrb(rom_dec.MWStrb), .s_MWStrb(rom_tgt.MWStrb),
        .m_MWLast(rom_dec.MWLast), .s_MWLast(rom_tgt.MWLast),
        .m_MWValid(rom_dec.MWValid), .s_MWValid(rom_tgt.MWValid),
        .m_MWReady(rom_dec.MWReady), .s_MWReady(rom_tgt.MWReady),
        .m_MBReady(rom_dec.MBReady), .s_MBReady(rom_tgt.MBReady),
        .m_MBResp(rom_dec.MBResp), .s_MBResp(rom_tgt.MBResp),
        .m_MBValid(rom_dec.MBValid), .s_MBValid(rom_tgt.MBValid),
        .m_MARAddr(rom_dec.MARAddr), .s_MARAddr(rom_tgt.MARAddr),
        .m_MARLen(rom_dec.MARLen), .s_MARLen(rom_tgt.MARLen),
        .m_MARSize(rom_dec.MARSize), .s_MARSize(rom_tgt.MARSize),
        .m_MARBurst(rom_dec.MARBurst), .s_MARBurst(rom_tgt.MARBurst),
        .m_MARValid(rom_dec.MARValid), .s_MARValid(rom_tgt.MARValid),
        .m_MARReady(rom_dec.MARReady), .s_MARReady(rom_tgt.MARReady),
        .m_MRReady(rom_dec.MRReady), .s_MRReady(rom_tgt.MRReady),
        .m_MRRData(rom_dec.MRRData), .s_MRRData(rom_tgt.MRRData),
        .m_MRRResp(rom_dec.MRRResp), .s_MRRResp(rom_tgt.MRRResp),
        .m_MRRLast(rom_dec.MRRLast), .s_MRRLast(rom_tgt.MRRLast),
        .m_MRRValid(rom_dec.MRRValid), .s_MRRValid(rom_tgt.MRRValid)
    );

    axi_random_stall #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) ApbStalls
    (
        .clk(clk),
        .m_MAWAddr(apb_dec.MAWAddr), .s_MAWAddr(apb_tgt.MAWAddr),
        .m_MAWLen(apb_dec.MAWLen), .s_MAWLen(apb_tgt.MAWLen),
        .m_MAWSize(apb_dec.MAWSize), .s_MAWSize(apb_tgt.MAWSize),
        .m_MAWBurst(apb_dec.MAWBurst), .s_MAWBurst(apb_tgt.MAWBurst),
        .m_MAWValid(apb_dec.MAWValid), .s_MAWValid(apb_tgt.MAWValid),
        .m_MAWReady(apb_dec.MAWReady), .s_MAWReady(apb_tgt.MAWReady),
        .m_MWData(apb_dec.MWData), .s_MWData(apb_tgt.MWData),
        .m_MWStrb(apb_dec.MWStrb), .s_MWStrb(apb_tgt.MWStrb),
        .m_MWLast(apb_dec.MWLast), .s_MWLast(apb_tgt.MWLast),
        .m_MWValid(apb_dec.MWValid), .s_MWValid(apb_tgt.MWValid),
        .m_MWReady(apb_dec.MWReady), .s_MWReady(apb_tgt.MWReady),
        .m_MBReady(apb_dec.MBReady), .s_MBReady(apb_tgt.MBReady),
        .m_MBResp(apb_dec.MBResp), .s_MBResp(apb_tgt.MBResp),
        .m_MBValid(apb_dec.MBValid), .s_MBValid(apb_tgt.MBValid),
        .m_MARAddr(apb_dec.MARAddr), .s_MARAddr(apb_tgt.MARAddr),
        .m_MARLen(apb_dec.MARLen), .s_MARLen(apb_tgt.MARLen),
        .m_MARSize(apb_dec.MARSize), .s_MARSize(apb_tgt.MARSize),
        .m_MARBurst(apb_dec.MARBurst), .s_MARBurst(apb_tgt.MARBurst),
        .m_MARValid(apb_dec.MARValid), .s_MARValid(apb_tgt.MARValid),
        .m_MARReady(apb_dec.MARReady), .s_MARReady(apb_tgt.MARReady),
        .m_MRReady(apb_dec.MRReady), .s_MRReady(apb_tgt.MRReady),
        .m_MRRData(apb_dec.MRRData), .s_MRRData(apb_tgt.MRRData),
        .m_MRRResp(apb_dec.MRRResp), .s_MRRResp(apb_tgt.MRRResp),
        .m_MRRLast(apb_dec.MRRLast), .s_MRRLast(apb_tgt.MRRLast),
        .m_MRRValid(apb_dec.MRRValid), .s_MRRValid(apb_tgt.MRRValid)
    );

    axi_random_stall #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) ClintStalls
    (
        .clk(clk),
        .m_MAWAddr(clint_dec.MAWAddr), .s_MAWAddr(clint_tgt.MAWAddr),
        .m_MAWLen(clint_dec.MAWLen), .s_MAWLen(clint_tgt.MAWLen),
        .m_MAWSize(clint_dec.MAWSize), .s_MAWSize(clint_tgt.MAWSize),
        .m_MAWBurst(clint_dec.MAWBurst), .s_MAWBurst(clint_tgt.MAWBurst),
        .m_MAWValid(clint_dec.MAWValid), .s_MAWValid(clint_tgt.MAWValid),
        .m_MAWReady(clint_dec.MAWReady), .s_MAWReady(clint_tgt.MAWReady),
        .m_MWData(clint_dec.MWData), .s_MWData(clint_tgt.MWData),
        .m_MWStrb(clint_dec.MWStrb), .s_MWStrb(clint_tgt.MWStrb),
        .m_MWLast(clint_dec.MWLast), .s_MWLast(clint_tgt.MWLast),
        .m_MWValid(clint_dec.MWValid), .s_MWValid(clint_tgt.MWValid),
        .m_MWReady(clint_dec.MWReady), .s_MWReady(clint_tgt.MWReady),
        .m_MBReady(clint_dec.MBReady), .s_MBReady(clint_tgt.MBReady),
        .m_MBResp(clint_dec.MBResp), .s_MBResp(clint_tgt.MBResp),
        .m_MBValid(clint_dec.MBValid), .s_MBValid(clint_tgt.MBValid),
        .m_MARAddr(clint_dec.MARAddr), .s_MARAddr(clint_tgt.MARAddr),
        .m_MARLen(clint_dec.MARLen), .s_MARLen(clint_tgt.MARLen),
        .m_MARSize(clint_dec.MARSize), .s_MARSize(clint_tgt.MARSize),
        .m_MARBurst(clint_dec.MARBurst), .s_MARBurst(clint_tgt.MARBurst),
        .m_MARValid(clint_dec.MARValid), .s_MARValid(clint_tgt.MARValid),
        .m_MARReady(clint_dec.MARReady), .s_MARReady(clint_tgt.MARReady),
        .m_MRReady(clint_dec.MRReady), .s_MRReady(clint_tgt.MRReady),
        .m_MRRData(clint_dec.MRRData), .s_MRRData(clint_tgt.MRRData),
        .m_MRRResp(clint_dec.MRRResp), .s_MRRResp(clint_tgt.MRRResp),
        .m_MRRLast(clint_dec.MRRLast), .s_MRRLast(clint_tgt.MRRLast),
        .m_MRRValid(clint_dec.MRRValid), .s_MRRValid(clint_tgt.MRRValid)
    );

    axi_sparse_ram #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE), .KEYED_ERR(1'b1)) Dram
    (
        .clk(clk),
        .rst(intf.rst),
        .MAWAddr(dram_tgt.MAWAddr),
        .MAWLen(dram_tgt.MAWLen),
        .MAWSize(dram_tgt.MAWSize),
        .MAWBurst(dram_tgt.MAWBurst),
        .MAWValid(dram_tgt.MAWValid),
        .MAWReady(dram_tgt.MAWReady),
        .MWData(dram_tgt.MWData),
        .MWStrb(dram_tgt.MWStrb),
        .MWLast(dram_tgt.MWLast),
        .MWValid(dram_tgt.MWValid),
        .MWReady(dram_tgt.MWReady),
        .MBReady(dram_tgt.MBReady),
        .MBResp(dram_tgt.MBResp),
        .MBValid(dram_tgt.MBValid),
        .MARAddr(dram_tgt.MARAddr),
        .MARLen(dram_tgt.MARLen),
        .MARSize(dram_tgt.MARSize),
        .MARBurst(dram_tgt.MARBurst),
        .MARValid(dram_tgt.MARValid),
        .MARReady(dram_tgt.MARReady),
        .MRReady(dram_tgt.MRReady),
        .MRRData(dram_tgt.MRRData),
        .MRRResp(dram_tgt.MRRResp),
        .MRRLast(dram_tgt.MRRLast),
        .MRRValid(dram_tgt.MRRValid)
    );

    boot_rom #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE), .ROM_LOG2(SOC_ROM_LOG2)) Rom
    (
        .clk(clk),
        .rst(intf.rst),
        .MAWAddr(rom_tgt.MAWAddr),
        .MAWLen(rom_tgt.MAWLen),
        .MAWSize(rom_tgt.MAWSize),
        .MAWBurst(rom_tgt.MAWBurst),
        .MAWValid(rom_tgt.MAWValid),
        .MAWReady(rom_tgt.MAWReady),
        .MWData(rom_tgt.MWData),
        .MWStrb(rom_tgt.MWStrb),
        .MWLast(rom_tgt.MWLast),
        .MWValid(rom_tgt.MWValid),
        .MWReady(rom_tgt.MWReady),
        .MBReady(rom_tgt.MBReady),
        .MBResp(rom_tgt.MBResp),
        .MBValid(rom_tgt.MBValid),
        .MARAddr(rom_tgt.MARAddr),
        .MARLen(rom_tgt.MARLen),
        .MARSize(rom_tgt.MARSize),
        .MARBurst(rom_tgt.MARBurst),
        .MARValid(rom_tgt.MARValid),
        .MARReady(rom_tgt.MARReady),
        .MRReady(rom_tgt.MRReady),
        .MRRData(rom_tgt.MRRData),
        .MRRResp(rom_tgt.MRRResp),
        .MRRLast(rom_tgt.MRRLast),
        .MRRValid(rom_tgt.MRRValid)
    );

    axi_apb_bridge #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE), .OFF_W(SOC_PLIC_LOG2),
        .NDEV(3), .DEV_BASE({SOC_UART_BASE, SOC_PLIC_BASE, SOC_FINISHER_BASE}),
        .DEV_LOG2({8'(SOC_UART_LOG2), 8'(SOC_PLIC_LOG2), 8'(SOC_FINISHER_LOG2)})) Bridge
    (
        .clk(clk),
        .rst(intf.rst),
        .PClk(PClk),
        .PRst(PRst),
        .MAWAddr(apb_tgt.MAWAddr),
        .MAWLen(apb_tgt.MAWLen),
        .MAWSize(apb_tgt.MAWSize),
        .MAWBurst(apb_tgt.MAWBurst),
        .MAWValid(apb_tgt.MAWValid),
        .MAWReady(apb_tgt.MAWReady),
        .MWData(apb_tgt.MWData),
        .MWStrb(apb_tgt.MWStrb),
        .MWLast(apb_tgt.MWLast),
        .MWValid(apb_tgt.MWValid),
        .MWReady(apb_tgt.MWReady),
        .MBReady(apb_tgt.MBReady),
        .MBResp(apb_tgt.MBResp),
        .MBValid(apb_tgt.MBValid),
        .MARAddr(apb_tgt.MARAddr),
        .MARLen(apb_tgt.MARLen),
        .MARSize(apb_tgt.MARSize),
        .MARBurst(apb_tgt.MARBurst),
        .MARValid(apb_tgt.MARValid),
        .MARReady(apb_tgt.MARReady),
        .MRReady(apb_tgt.MRReady),
        .MRRData(apb_tgt.MRRData),
        .MRRResp(apb_tgt.MRRResp),
        .MRRLast(apb_tgt.MRRLast),
        .MRRValid(apb_tgt.MRRValid),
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

    axi_apb_bridge #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE), .OFF_W(SOC_CLINT_LOG2),
        .NDEV(1), .DEV_BASE(SOC_CLINT_BASE), .DEV_LOG2(8'(SOC_CLINT_LOG2))) ClintBridge
    (
        .clk(clk),
        .rst(intf.rst),
        .PClk(CClk),
        .PRst(CRstSel),
        .MAWAddr(CbAWAddr),
        .MAWLen(CbAWLen),
        .MAWSize(CbAWSize),
        .MAWBurst(CbAWBurst),
        .MAWValid(CbAWValid),
        .MAWReady(clint_tgt.MAWReady),
        .MWData(CbWData),
        .MWStrb(CbWStrb),
        .MWLast(CbWLast),
        .MWValid(CbWValid),
        .MWReady(clint_tgt.MWReady),
        .MBReady(CbBReady),
        .MBResp(clint_tgt.MBResp),
        .MBValid(clint_tgt.MBValid),
        .MARAddr(CbARAddr),
        .MARLen(CbARLen),
        .MARSize(CbARSize),
        .MARBurst(CbARBurst),
        .MARValid(CbARValid),
        .MARReady(clint_tgt.MARReady),
        .MRReady(CbRReady),
        .MRRData(clint_tgt.MRRData),
        .MRRResp(clint_tgt.MRRResp),
        .MRRLast(clint_tgt.MRRLast),
        .MRRValid(clint_tgt.MRRValid),
        .PAddr(CPAddr),
        .PWrite(CPWrite),
        .PWData(CPWData),
        .PStrb(CPStrb),
        .PEnable(CPEnable),
        .PSplit(CPSplit),
        .PSel(PSelClint),
        .PRData(PRDataClint),
        .PReady(PReadyClint),
        .PSlvErr(PSlvErrClint)
    );

    bus_apb_model #(.OFF_W(12)) FinisherModel (.clk(PClk), .rst(PRst), .PSel(PSelFinisher), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[11:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataFinisher), .PReady(PReadyFinisher), .PSlvErr(PSlvErrFinisher));
    bus_apb_model #(.OFF_W(16)) ClintModel (.clk(CClk), .rst(CRstSel), .PSel(PSelClint), .PEnable(CPEnable), .PWrite(CPWrite),
        .PAddr(CPAddr), .PWData(CPWData), .PStrb(CPStrb), .PRData(PRDataClint), .PReady(PReadyClint), .PSlvErr(PSlvErrClint));
    bus_apb_model #(.OFF_W(26)) PlicModel (.clk(PClk), .rst(PRst), .PSel(PSelPlic), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[25:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataPlic), .PReady(PReadyPlic), .PSlvErr(PSlvErrPlic));
    bus_apb_model #(.OFF_W(8)) UartModel (.clk(PClk), .rst(PRst), .PSel(PSelUart), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[7:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataUart), .PReady(PReadyUart), .PSlvErr(PSlvErrUart));

    // Selects the AXI inputs of the CLINT bridge: the decoder path, or the directed probe while the probe runs.
    always_comb
    begin
        if (CbProbe)
        begin
            CbAWAddr  = PrAWAddr;
            CbAWLen   = PrAWLen;
            CbAWSize  = PrAWSize;
            CbAWBurst = PrAWBurst;
            CbAWValid = PrAWValid;
            CbWData   = PrWData;
            CbWStrb   = PrWStrb;
            CbWLast   = PrWLast;
            CbWValid  = PrWValid;
            CbBReady  = PrBReady;
            CbARAddr  = PrARAddr;
            CbARLen   = PrARLen;
            CbARSize  = PrARSize;
            CbARBurst = PrARBurst;
            CbARValid = PrARValid;
            CbRReady  = PrRReady;
        end
        else
        begin
            CbAWAddr  = clint_tgt.MAWAddr;
            CbAWLen   = clint_tgt.MAWLen;
            CbAWSize  = clint_tgt.MAWSize;
            CbAWBurst = clint_tgt.MAWBurst;
            CbAWValid = clint_tgt.MAWValid;
            CbWData   = clint_tgt.MWData;
            CbWStrb   = clint_tgt.MWStrb;
            CbWLast   = clint_tgt.MWLast;
            CbWValid  = clint_tgt.MWValid;
            CbBReady  = clint_tgt.MBReady;
            CbARAddr  = clint_tgt.MARAddr;
            CbARLen   = clint_tgt.MARLen;
            CbARSize  = clint_tgt.MARSize;
            CbARBurst = clint_tgt.MARBurst;
            CbARValid = clint_tgt.MARValid;
            CbRReady  = clint_tgt.MRReady;
        end
    end

    // Counts the CClk cycles in which the CLINT APB device is selected.
    always @(posedge CClk)
    begin
        if (PSelClint)
            CbPselCnt <= CbPselCnt + 1;
    end

    // Reads one address through the probe and checks that every R beat of the burst returns the expected response with no APB select.
    task automatic cb_read (input logic [CB_AW-1:0] a, input logic [7:0] len, input axi_resp_t exp);
        int unsigned cyc = 0;
        int unsigned beats = 0;
        int unsigned psel0 = CbPselCnt;
        PrARAddr  <= a;
        PrARLen   <= len;
        PrARSize  <= CACHE_AXI_SIZE'(2);
        PrARBurst <= INCR;
        PrARValid <= 1'b1;
        PrRReady  <= 1'b1;
        forever
        begin
            @(posedge clk);
            cyc++;
            if (cyc > 2000)
            begin
                `uvm_error("bus_top", $sformatf("probe read did not finish: addr=%h", a))
                break;
            end
            if (PrARValid && clint_tgt.MARReady)
                PrARValid <= 1'b0;
            if (clint_tgt.MRRValid && PrRReady)
            begin
                beats++;
                if (clint_tgt.MRRResp !== exp)
                    `uvm_error("bus_top", $sformatf("probe read addr=%h beat=%0d resp=%s expected %s", a, beats, clint_tgt.MRRResp.name(), exp.name()))
                if (clint_tgt.MRRLast)
                    break;
            end
        end
        PrRReady <= 1'b0;
        if (beats != 32'(len) + 1)
            `uvm_error("bus_top", $sformatf("probe read addr=%h returned %0d beats, expected %0d", a, beats, 32'(len) + 1))
        if (CbPselCnt != psel0)
            `uvm_error("bus_top", $sformatf("probe read addr=%h started an APB transfer", a))
        @(posedge clk);
    endtask:cb_read

    // Writes one word through the probe and checks that the B response is the expected response with no APB select.
    task automatic cb_write (input logic [CB_AW-1:0] a, input axi_resp_t exp);
        int unsigned cyc = 0;
        int unsigned psel0 = CbPselCnt;
        PrAWAddr  <= a;
        PrAWLen   <= 8'd0;
        PrAWSize  <= CACHE_AXI_SIZE'(2);
        PrAWBurst <= INCR;
        PrAWValid <= 1'b1;
        PrWData   <= CB_DW'(64'hA5A5_5A5A_C3C3_3C3C);
        PrWStrb   <= '1;
        PrWLast   <= 1'b1;
        PrWValid  <= 1'b1;
        PrBReady  <= 1'b1;
        forever
        begin
            @(posedge clk);
            cyc++;
            if (cyc > 2000)
            begin
                `uvm_error("bus_top", $sformatf("probe write did not finish: addr=%h", a))
                break;
            end
            if (PrAWValid && clint_tgt.MAWReady)
                PrAWValid <= 1'b0;
            if (PrWValid && clint_tgt.MWReady)
                PrWValid <= 1'b0;
            if (clint_tgt.MBValid && PrBReady)
            begin
                if (clint_tgt.MBResp !== exp)
                    `uvm_error("bus_top", $sformatf("probe write addr=%h resp=%s expected %s", a, clint_tgt.MBResp.name(), exp.name()))
                break;
            end
        end
        PrBReady <= 1'b0;
        if (CbPselCnt != psel0)
            `uvm_error("bus_top", $sformatf("probe write addr=%h started an APB transfer", a))
        @(posedge clk);
    endtask:cb_write

    // Reads and writes addresses the AXI decoder never routes to the CLINT bridge and expects DECERR without an APB transfer.
    initial
    begin
        logic [31:0] holes [8] = '{32'h0204_0000, 32'h0204_0020, 32'h0204_BFF8, 32'h0201_0000,
                                   32'h0202_0000, 32'h0220_0000, 32'h0300_0000, 32'h0000_0000};
        PrAWValid = 1'b0;
        PrARValid = 1'b0;
        PrWValid  = 1'b0;
        PrWLast   = 1'b0;
        PrBReady  = 1'b0;
        PrRReady  = 1'b0;
        PrAWAddr  = '0;
        PrARAddr  = '0;
        PrAWLen   = '0;
        PrARLen   = '0;
        PrAWSize  = '0;
        PrARSize  = '0;
        PrAWBurst = INCR;
        PrARBurst = INCR;
        PrWData   = '0;
        PrWStrb   = '0;
        wait (intf.rst === 1'b1);
        repeat (100) @(posedge clk);
        CbProbe <= 1'b1;
        @(posedge clk);
        foreach (holes[i])
        begin
            cb_read(CB_AW'(holes[i]), 8'd0, AXI_DECERR);
            cb_write(CB_AW'(holes[i]), AXI_DECERR);
        end
        cb_read(CB_AW'(holes[0]), 8'd1, AXI_DECERR);
        CbProbe <= 1'b0;
        @(posedge clk);
        intf.apbq.delete();
        intf.ProbeDone = 1'b1;
    end

    // Maps the APB select and handshake signals onto the monitor interface.
    always_comb
    begin
        intf.PSel     = {PSelUart, PSelPlic, 1'b0, PSelFinisher};
        intf.PReady   = {PReadyUart, PReadyPlic, 1'b0, PReadyFinisher};
        intf.PEnable  = PEnable;
        intf.PWrite   = PWrite;
        intf.PAddr    = PAddr;
        intf.PWData   = PWData;
        intf.PStrb    = PStrb;
        intf.PSplit = PSplit;
        intf.PRData[0] = PRDataFinisher;
        intf.PRData[1] = '0;
        intf.PRData[2] = PRDataPlic;
        intf.PRData[3] = PRDataUart;
        intf.CPSel    = PSelClint;
        intf.CPReady  = PReadyClint;
        intf.CPEnable = CPEnable;
        intf.CPWrite  = CPWrite;
        intf.CPAddr   = CPAddr;
        intf.CPWData  = CPWData;
        intf.CPStrb   = CPStrb;
        intf.CPSplit = CPSplit;
        intf.CPRData  = PRDataClint;
    end

    decoder_window_probe #(.DRAM_LOG2(25)) Window32M (.clk(clk));
    decoder_window_probe #(.DRAM_LOG2(27)) Window128M (.clk(clk));

    bind axi_decoder : bus_top.DUT AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DecoderAxi (.*);
    bind axi_decoder : bus_top.DUT decoder_sva#(.ADDR_WIDTH(ADDR_WIDTH), .CLINT_BASE(CLINT_BASE), .CLINT_LOG2(CLINT_LOG2), .IO_BASE(IO_BASE),
        .IO_LIMIT(IO_LIMIT), .ROM_BASE(ROM_BASE), .ROM_LOG2(ROM_LOG2), .DRAM_BASE(DRAM_BASE), .DRAM_LOG2(DRAM_LOG2)) DecoderSva
        (.*, .kDram(TgtDram), .kRom(TgtRom), .kApb(TgtApb), .kClint(TgtClint));
    bind axi_decoder : bus_top.DUT decoder_payload_sva #(ADDR_WIDTH + 8 + AXI_SIZE + $bits(shared_pkg::axi_burst_t)) AwPayloadSva
        (.clk, .rst, .Valid({DramAWValid, RomAWValid, ApbAWValid, ClintAWValid}),
         .Target({{DramAWAddr, DramAWLen, DramAWSize, DramAWBurst},
                  {RomAWAddr, RomAWLen, RomAWSize, RomAWBurst},
                  {ApbAWAddr, ApbAWLen, ApbAWSize, ApbAWBurst},
                  {ClintAWAddr, ClintAWLen, ClintAWSize, ClintAWBurst}}),
         .Manager({MAWAddr, MAWLen, MAWSize, MAWBurst}));
    bind axi_decoder : bus_top.DUT decoder_payload_sva #(ADDR_WIDTH + 8 + AXI_SIZE + $bits(shared_pkg::axi_burst_t)) ArPayloadSva
        (.clk, .rst, .Valid({DramARValid, RomARValid, ApbARValid, ClintARValid}),
         .Target({{DramARAddr, DramARLen, DramARSize, DramARBurst},
                  {RomARAddr, RomARLen, RomARSize, RomARBurst},
                  {ApbARAddr, ApbARLen, ApbARSize, ApbARBurst},
                  {ClintARAddr, ClintARLen, ClintARSize, ClintARBurst}}),
         .Manager({MARAddr, MARLen, MARSize, MARBurst}));
    bind axi_decoder : bus_top.DUT decoder_payload_sva #(DATA_WIDTH + DATA_WIDTH/8 + 1) WPayloadSva
        (.clk, .rst, .Valid({DramWValid, RomWValid, ApbWValid, ClintWValid}),
         .Target({{DramWData, DramWStrb, DramWLast},
                  {RomWData, RomWStrb, RomWLast},
                  {ApbWData, ApbWStrb, ApbWLast},
                  {ClintWData, ClintWStrb, ClintWLast}}),
         .Manager({MWData, MWStrb, MWLast}));
    bind axi_sparse_ram AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DramAxi (.*);
    bind boot_rom AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) RomAxi (.*);
    bind axi_apb_bridge AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) BridgeAxi (.*);
    bind axi_apb_bridge bus_sva #(.NDEV(NDEV), .OFF_W(OFF_W), .DATA_WIDTH(DATA_WIDTH)) BusSva (.*);
    bind axi_apb_bridge bus_split_sva #(.NDEV(NDEV), .OFF_W(OFF_W), .DATA_WIDTH(DATA_WIDTH)) SplitSva (.*);

    // Bench clocks: periods and PClk phase from the command line.
    initial
    begin
        void'($value$plusargs("ACLK_NS=%d", AclkNs));
        void'($value$plusargs("PCLK_NS=%d", PclkNs));
        void'($value$plusargs("PCLK_PHASE_NS=%d", PclkPhase));
        ClintAsync = $value$plusargs("CLINT_PCLK_NS=%d", ClintNs) && (ClintNs != 0);
        fork
            begin
                clk = 0;
                forever
                begin
                    #(AclkNs - AclkNs/2)
                    begin
                        clk = 1;
                        if (!ClintAsync)
                            CClk = 1;
                    end
                    #(AclkNs/2)
                    begin
                        clk = 0;
                        if (!ClintAsync)
                            CClk = 0;
                    end
                end
            end
            begin
                if (ClintAsync)
                begin
                    CClk = 0;
                    #(ClintPhase);
                    forever
                    begin
                        #(ClintNs - ClintNs/2) CClk = 1;
                        #(ClintNs/2) CClk = 0;
                    end
                end
            end
            begin
                PClk = 0;
                #(PclkPhase);
                forever
                begin
                    #(PclkNs - PclkNs/2) PClk = 1;
                    #(PclkNs/2) PClk = 0;
                end
            end
        join
    end

    // Switches a default run to a slow ACLK and fast PCLK once half of the AXI address handshakes have completed.
    initial
    begin
        int unsigned Hs = 0;
        if (!($test$plusargs("ACLK_NS") || $test$plusargs("PCLK_NS") || $test$plusargs("PCLK_PHASE_NS") || $test$plusargs("CLINT_PCLK_NS")))
        begin
            while (Hs < 10000)
            begin
                @(posedge clk);
                if (intf.MARValid && intf.MARReady)
                    Hs++;
                if (intf.MAWValid && intf.MAWReady)
                    Hs++;
            end
            AclkNs = 37;
            PclkNs = 10;
        end
    end

    // PRESETn: asserts with the bench reset, releases after two PClk edges.
    always @(posedge PClk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            PRstMeta <= 1'b0;
            PRst     <= 1'b0;
        end
        else
        begin
            PRstMeta <= 1'b1;
            PRst     <= PRstMeta;
        end
    end

    // PRESETn of the CLINT bridge (own clock only): asserts with the bench reset, releases after two CClk edges.
    always @(posedge CClk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            CRstMeta <= 1'b0;
            CRst     <= 1'b0;
        end
        else
        begin
            CRstMeta <= 1'b1;
            CRst     <= CRstMeta;
        end
    end

    // Selects the CLINT bridge reset: synchronized bench reset when the CLINT clock is asynchronous, else the bench reset.
    always_comb
    begin
        if (ClintAsync)
            CRstSel = CRst;
        else
            CRstSel = intf.rst;
    end

    // Stall shims default to 25 % unless the command line gives +AXI_STALL_PCT.
    initial
    begin
        #1;
        if (!$test$plusargs("AXI_STALL_PCT"))
        begin
            DramStalls.stall_pct = 25;
            RomStalls.stall_pct = 25;
            ApbStalls.stall_pct = 25;
            ClintStalls.stall_pct = 25;
        end
    end

    // Selects the UVM test and starts it with the interface in the config database.
    initial
    begin
        string test_name;
        uvm_cmdline_processor clp;

        test_name = "bus_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "bus_test")
                test_name = "bus_test";
        end

        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual axi_agent_interface)::set(null, "", "AXI_INTF", axi_intf);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB0_INTF", finisher_apb);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB1_INTF", clint_apb);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB2_INTF", plic_apb);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB3_INTF", uart_apb);
        uvm_config_db #(virtual bus_interface)::set(null, "", "INTF", intf);
        run_test(test_name);
    end

endmodule

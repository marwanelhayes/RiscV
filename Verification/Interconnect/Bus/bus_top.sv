// =============================================================================
// bus_top.sv
// -----------------------------------------------------------------------------
// SoC bus testbench: the AXI master of bus_interface drives
//   axi_decoder -> { DRAM : axi_sparse_ram, ROM : boot_rom, I/O : axi_apb_bridge -> four bus_apb_model }
// Each decoder target port goes through an axi_random_stall shim (25 % stall per
// channel and cycle unless +AXI_STALL_PCT is given), so every handshake order is
// exercised. DUT = axi_decoder + boot_rom + axi_apb_bridge; the DRAM and the
// device register files are testbench models.
//
// Checkers bound here: AXI_Assertions on the decoder slave port and on every
// AXI target port (DRAM, ROM, bridge); APB_Assertions on every device port;
// bus_sva on the bridge.
// =============================================================================
module bus_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import bus_test_pkg::*;
    import shared_pkg::*;

    bit clk;

    bus_interface intf (clk);

    // AXI hops between the decoder master ports and their targets (wire bundles)
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) dram_dec (clk), dram_tgt (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) rom_dec (clk), rom_tgt (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) apb_dec (clk), apb_tgt (clk);

    // APB bus between the bridge and the device models
    logic [25:0] PAddr;
    logic        PWrite;
    logic [31:0] PWData;
    logic [3:0]  PStrb;
    logic        PEnable;
    logic        PSelFinisher, PSelClint, PSelPlic, PSelUart;
    logic [31:0] PRDataFinisher, PRDataClint, PRDataPlic, PRDataUart;
    logic        PReadyFinisher, PReadyClint, PReadyPlic, PReadyUart;
    logic        PSlvErrFinisher, PSlvErrClint, PSlvErrPlic, PSlvErrUart;

    // ─── DUT ──────────────────────────────────────────────────────────────────
    axi_decoder #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .IO_BASE(SOC_IO_BASE), .IO_LIMIT(SOC_IO_LIMIT), .ROM_BASE(SOC_ROM_BASE), .ROM_LOG2(SOC_ROM_LOG2),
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
        .ApbRValid(apb_dec.MRRValid)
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

    axi_sparse_ram #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) Dram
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
        .FINISHER_LOG2(SOC_FINISHER_LOG2), .CLINT_LOG2(SOC_CLINT_LOG2), .PLIC_LOG2(SOC_PLIC_LOG2), .UART_LOG2(SOC_UART_LOG2),
        .FINISHER_BASE(SOC_FINISHER_BASE), .CLINT_BASE(SOC_CLINT_BASE), .PLIC_BASE(SOC_PLIC_BASE), .UART_BASE(SOC_UART_BASE)) Bridge
    (
        .clk(clk),
        .rst(intf.rst),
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
        .PSelFinisher(PSelFinisher), .PRDataFinisher(PRDataFinisher), .PReadyFinisher(PReadyFinisher), .PSlvErrFinisher(PSlvErrFinisher),
        .PSelClint(PSelClint), .PRDataClint(PRDataClint), .PReadyClint(PReadyClint), .PSlvErrClint(PSlvErrClint),
        .PSelPlic(PSelPlic), .PRDataPlic(PRDataPlic), .PReadyPlic(PReadyPlic), .PSlvErrPlic(PSlvErrPlic),
        .PSelUart(PSelUart), .PRDataUart(PRDataUart), .PReadyUart(PReadyUart), .PSlvErrUart(PSlvErrUart)
    );

    // Device register files: each takes the low OFF_W bits of PAddr (finisher 12, CLINT 16, PLIC 26, UART 8)
    bus_apb_model #(.OFF_W(12)) FinisherModel (.clk(clk), .rst(intf.rst), .PSel(PSelFinisher), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[11:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataFinisher), .PReady(PReadyFinisher), .PSlvErr(PSlvErrFinisher));
    bus_apb_model #(.OFF_W(16)) ClintModel (.clk(clk), .rst(intf.rst), .PSel(PSelClint), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[15:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataClint), .PReady(PReadyClint), .PSlvErr(PSlvErrClint));
    bus_apb_model #(.OFF_W(26)) PlicModel (.clk(clk), .rst(intf.rst), .PSel(PSelPlic), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[25:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataPlic), .PReady(PReadyPlic), .PSlvErr(PSlvErrPlic));
    bus_apb_model #(.OFF_W(8)) UartModel (.clk(clk), .rst(intf.rst), .PSel(PSelUart), .PEnable(PEnable), .PWrite(PWrite),
        .PAddr(PAddr[7:0]), .PWData(PWData), .PStrb(PStrb), .PRData(PRDataUart), .PReady(PReadyUart), .PSlvErr(PSlvErrUart));

    // ─── Monitor view of the APB bus ──────────────────────────────────────────
    always_comb
    begin
        intf.PSel     = {PSelUart, PSelPlic, PSelClint, PSelFinisher};
        intf.PReady   = {PReadyUart, PReadyPlic, PReadyClint, PReadyFinisher};
        intf.PEnable  = PEnable;
        intf.PWrite   = PWrite;
        intf.PAddr    = PAddr;
        intf.PWData   = PWData;
        intf.PStrb    = PStrb;
        intf.PRData[0] = PRDataFinisher;
        intf.PRData[1] = PRDataClint;
        intf.PRData[2] = PRDataPlic;
        intf.PRData[3] = PRDataUart;
    end

    // ─── Protocol checkers ────────────────────────────────────────────────────
    bind axi_decoder AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DecoderAxi (.*);
    bind axi_sparse_ram AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DramAxi (.*);
    bind boot_rom AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) RomAxi (.*);
    bind axi_apb_bridge AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) BridgeAxi (.*);

    bind axi_apb_bridge APB_Assertions #(.OFF_W(OFF_W)) ApbFinisher
        (.clk, .rst, .PSelAny(|{PSelFinisher, PSelClint, PSelPlic, PSelUart}), .PSel(PSelFinisher), .PEnable, .PWrite, .PAddr, .PWData, .PStrb, .PReady(PReadyFinisher), .PSlvErr(PSlvErrFinisher));
    bind axi_apb_bridge APB_Assertions #(.OFF_W(OFF_W)) ApbClint
        (.clk, .rst, .PSelAny(|{PSelFinisher, PSelClint, PSelPlic, PSelUart}), .PSel(PSelClint), .PEnable, .PWrite, .PAddr, .PWData, .PStrb, .PReady(PReadyClint), .PSlvErr(PSlvErrClint));
    bind axi_apb_bridge APB_Assertions #(.OFF_W(OFF_W)) ApbPlic
        (.clk, .rst, .PSelAny(|{PSelFinisher, PSelClint, PSelPlic, PSelUart}), .PSel(PSelPlic), .PEnable, .PWrite, .PAddr, .PWData, .PStrb, .PReady(PReadyPlic), .PSlvErr(PSlvErrPlic));
    bind axi_apb_bridge APB_Assertions #(.OFF_W(OFF_W)) ApbUart
        (.clk, .rst, .PSelAny(|{PSelFinisher, PSelClint, PSelPlic, PSelUart}), .PSel(PSelUart), .PEnable, .PWrite, .PAddr, .PWData, .PStrb, .PReady(PReadyUart), .PSlvErr(PSlvErrUart));
    bind axi_apb_bridge bus_sva BusSva (.*);

    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Stall shims default to 25 % unless the command line gives +AXI_STALL_PCT
    initial
    begin
        #1;
        if (!$test$plusargs("AXI_STALL_PCT"))
        begin
            DramStalls.stall_pct = 25;
            RomStalls.stall_pct = 25;
            ApbStalls.stall_pct = 25;
        end
    end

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

        uvm_config_db #(virtual bus_interface)::set(null, "", "INTF", intf);
        run_test(test_name);
    end

endmodule

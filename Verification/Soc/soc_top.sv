// =============================================================================
// soc_top.sv
// -----------------------------------------------------------------------------
// SoC system bench: riscv_soc (core at VIRT_MAP, boot ROM, AXI
// decoder, AXI->APB bridge, finisher, CLINT, PLIC, UART) with a sparse DRAM
// model (axi_sparse_ram) on its DRAM port, the program image at SOC_DRAM_BASE.
// soc_test (soc_test_pkg) runs it to the finisher write; contract in
// Verification/Soc/README.md.
//
// Checkers bound here:
//   - commit_checker on the core at MAP = VIRT_MAP with the MMIO feed (the
//     uncached_port access of the M instruction), ISS + Spike (+SPIKE)
//   - AXI_Assertions on the core master port (axi_arbiter) and on every decoder
//     target port (DRAM model, boot ROM, bridge; the decoder slave port is the
//     core port); APB_Assertions on every device port; axi_arbiter_sva
// The boot ROM words reach the ISS and Spike through publish_rom(), which reads
// them from DUT.Rom before any initial block runs.
// =============================================================================
module soc_top
#(
    parameter string PROGRAM_DIR = ""   // program image directory: vsim -gPROGRAM_DIR=<dir>
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import soc_test_pkg::*;

    localparam int ROM_WORDS = 2**(SOC_ROM_LOG2 - 2);

    bit clk;

    soc_interface intf (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) dram_bus (clk);

    riscv_soc #(
        .DATA_WIDTH(FINAL_DATA_WIDTH),
        .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE),
        .TIMEBASE_DIV(SOC_TIMEBASE_DIV)
    )
    DUT
    (
        .clk(clk),
        .rst(intf.rst),
        .DramAWAddr(dram_bus.MAWAddr),
        .DramAWLen(dram_bus.MAWLen),
        .DramAWSize(dram_bus.MAWSize),
        .DramAWBurst(dram_bus.MAWBurst),
        .DramAWValid(dram_bus.MAWValid),
        .DramAWReady(dram_bus.MAWReady),
        .DramWData(dram_bus.MWData),
        .DramWStrb(dram_bus.MWStrb),
        .DramWLast(dram_bus.MWLast),
        .DramWValid(dram_bus.MWValid),
        .DramWReady(dram_bus.MWReady),
        .DramBReady(dram_bus.MBReady),
        .DramBResp(dram_bus.MBResp),
        .DramBValid(dram_bus.MBValid),
        .DramARAddr(dram_bus.MARAddr),
        .DramARLen(dram_bus.MARLen),
        .DramARSize(dram_bus.MARSize),
        .DramARBurst(dram_bus.MARBurst),
        .DramARValid(dram_bus.MARValid),
        .DramARReady(dram_bus.MARReady),
        .DramRReady(dram_bus.MRReady),
        .DramRData(dram_bus.MRRData),
        .DramRResp(dram_bus.MRRResp),
        .DramRLast(dram_bus.MRRLast),
        .DramRValid(dram_bus.MRRValid),
        .UartTxByte(intf.UartTxByte),
        .UartTxValid(intf.UartTxValid),
        .UartRxByte(intf.UartRxByte),
        .UartRxValid(intf.UartRxValid),
        .SimFinish(intf.SimFinish),
        .SimPass(intf.SimPass),
        .SimCode(intf.SimCode)
    );

    axi_sparse_ram #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) Dram
    (
        .clk(clk),
        .rst(intf.rst),
        .MAWAddr(dram_bus.MAWAddr),
        .MAWLen(dram_bus.MAWLen),
        .MAWSize(dram_bus.MAWSize),
        .MAWBurst(dram_bus.MAWBurst),
        .MAWValid(dram_bus.MAWValid),
        .MAWReady(dram_bus.MAWReady),
        .MWData(dram_bus.MWData),
        .MWStrb(dram_bus.MWStrb),
        .MWLast(dram_bus.MWLast),
        .MWValid(dram_bus.MWValid),
        .MWReady(dram_bus.MWReady),
        .MBReady(dram_bus.MBReady),
        .MBResp(dram_bus.MBResp),
        .MBValid(dram_bus.MBValid),
        .MARAddr(dram_bus.MARAddr),
        .MARLen(dram_bus.MARLen),
        .MARSize(dram_bus.MARSize),
        .MARBurst(dram_bus.MARBurst),
        .MARValid(dram_bus.MARValid),
        .MARReady(dram_bus.MARReady),
        .MRReady(dram_bus.MRReady),
        .MRRData(dram_bus.MRRData),
        .MRRResp(dram_bus.MRRResp),
        .MRRLast(dram_bus.MRRLast),
        .MRRValid(dram_bus.MRRValid)
    );

    always_comb
    begin
        dram_bus.rst = intf.rst;
    end

    // The boot ROM content as the DUT holds it, for the ISS and Spike (commit_checker)
    function automatic bit publish_rom ();
        riscv_iss_pkg::soc_rom_words.delete();
        for (int i = 0; i < ROM_WORDS; i++)
            riscv_iss_pkg::soc_rom_words.push_back(DUT.Rom.rom_word((SOC_ROM_LOG2 - 2)'(i)));
        return 1'b1;
    endfunction:publish_rom

    // Published to the TB before any initial block runs (variable initializers)
    bit program_dir_set = tb_base_pkg::set_program_dir(PROGRAM_DIR);
    bit rom_published   = publish_rom();

    // ISA lock-step at the SoC map, with the MMIO feed of the uncached port
    bind DUT.Core commit_checker #(.MAP(VIRT_MAP), .RESET_VECTOR(SOC_RESET_VECTOR)) ISSChecker
    (
        .*,
        .ExternalInterruptM(Execute.ExternalInterruptM),
        .TimerInterruptM(Execute.TimerInterruptM),
        .SoftwareInterruptM(Execute.SoftwareInterruptM),
        .SExternalInterruptM(Execute.SExternalInterruptM),
        .MTime(Execute.MTimeM),
        .IsCompressedM(Execute.IsCompressedM),
        .MepcM(Execute.CSR.Mepc),
        .McauseM(Execute.CSR.Mcause),
        .MtvalM(Execute.CSR.Mtval),
        .SepcM(Execute.CSR.Sepc),
        .ScauseM(Execute.CSR.Scause),
        .StvalM(Execute.CSR.Stval),
        .PrivModeM(Execute.CSR.PrivMode),
        .FflagsM(Execute.CSR.Fflags),
        .MStatusFSM(Execute.CSR.MStatusFS),
        .AtomicStoreM(Memory.AmoM && Memory.CacheWriteEnM && Memory.CacheHitC),
        .AtomicStoreDataM(Memory.StoreSrcM),
        .UcValid(Memory.UcDone),
        .UcWrite(Memory.UcPort.IsWrite),
        .UcAddr({{(64-SOC_ADDR_WIDTH){1'b0}}, Memory.UcPort.Addr}),
        .UcRData(Memory.UcRData),
        .UcWData(Memory.UcPort.WData),
        .UcByteEn(Memory.UcPort.ByteEn)
    );

    // Bus protocol: core port, decoder targets, APB device ports
    bind axi_arbiter axi_arbiter_sva ArbiterSva (.*);
    bind axi_arbiter AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) CoreAxiProtocol (.*);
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

    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Program image (one 32-bit word per line, $readmemb format) into the DRAM from SOC_DRAM_BASE
    initial
    begin
        int          fd;
        int          n;
        logic [31:0] w;
        fd = $fopen(tb_base_pkg::program_file("binary1.txt"), "r");
        if (fd == 0)
            `uvm_fatal("SOC_TOP", $sformatf("cannot open %s", tb_base_pkg::program_file("binary1.txt")))
        n = 0;
        while ($fscanf(fd, "%b\n", w) == 1)
        begin
            for (int i = 0; i < 4; i++)
                Dram.mem[SOC_ADDR_WIDTH'(SOC_DRAM_BASE) + SOC_ADDR_WIDTH'(4*n + i)] = w[8*i +: 8];
            n++;
        end
        $fclose(fd);
    end

    initial
    begin
        uvm_config_db #(virtual soc_interface)::set(null, "", "INTF", intf);
        run_test("soc_test");
    end

endmodule

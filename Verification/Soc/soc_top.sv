// Used by regress.sh as the Questa top module for the SoC directed tests.
module soc_top
#(
    parameter string PROGRAM_DIR = "",
    parameter int    PCLK_DIV    = shared_pkg::SOC_PCLK_DIV
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import soc_test_pkg::*;

    localparam int ROM_WORDS = 2**(SOC_ROM_LOG2 - 2);

    bit clk;

    logic [7:0] UartTxByteP;
    logic       UartTxValidP;
    logic [7:0] UartRxByteP;
    logic       UartRxValidP;
    logic [7:0] TxQueue [$];
    logic [7:0] RxQueue [$];

    soc_interface intf (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) dram_bus (clk);

    bit [1:0] RtcPhase = '0;

    // Generate the registered 2.5 MHz timebase from the nominal 10 MHz clock.
    always @(posedge clk)
    begin
        RtcPhase <= RtcPhase + 2'd1;
    end

    riscv_soc #(
        .DATA_WIDTH(FINAL_DATA_WIDTH),
        .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE),
        .PCLK_DIV(PCLK_DIV)
    )
    DUT
    (
        .clk(clk),
        .rtc_i(RtcPhase[1]),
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
        .UartTxByte(UartTxByteP),
        .UartTxValid(UartTxValidP),
        .UartRxByte(UartRxByteP),
        .UartRxValid(UartRxValidP),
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

    // Drives the DRAM bus reset from the interface reset.
    always_comb
    begin
        dram_bus.rst = intf.rst;
    end

    logic [31:0] SnapshotHi;
    bit PairPending, PairWrite, SawCarry;
    logic [15:0] PairHighAddr;

    // Track the next accepted APB access even when idle cycles separate the two words.
    always @(posedge clk)
    begin
        if (!DUT.ARst)
        begin
            PairPending <= 0;
            SawCarry <= 0;
        end
        else if (DUT.CPSelClint && DUT.CPEnable && DUT.CPReadyClint)
        begin
            if (PairPending || DUT.CPSplit)
            begin
                if (!DUT.CPSplit || (PairPending != DUT.CPAddr[2]) ||
                    (PairPending && (PairWrite != DUT.CPWrite || PairHighAddr != DUT.CPAddr)))
                    `uvm_error("CLINT_PAIR", "Incomplete or reordered split transfer")
                if (PairPending && !PairWrite && PairHighAddr == 16'hbffc)
                begin
                    if (DUT.CPRDataClint !== SnapshotHi)
                        `uvm_error("CLINT_PAIR", "Torn mtime read")
                    if (SnapshotHi != DUT.MTime[63:32])
                    begin
                        SawCarry <= 1;
                        `uvm_info("CLINT_PAIR", "Split read crossed the low-word carry", UVM_LOW)
                    end
                end
                PairPending <= !PairPending;
                PairWrite <= DUT.CPWrite;
                PairHighAddr <= DUT.CPAddr + 16'd4;
                SnapshotHi <= DUT.MTime[63:32];
            end
        end
    end

    // Reject a rollover test that never sampled opposite sides of a carry.
    always @(posedge clk)
    begin
        if (intf.SimFinish && FINAL_DATA_WIDTH == 64 && uvm_is_match("*/clint_wide", PROGRAM_DIR) && !SawCarry)
            `uvm_error("CLINT_PAIR", "The wide-read test did not cross a carry")
    end

    // A staged low compare write must never expose a partial deadline to MTIP.
    a_snap_write: assert property (@(posedge clk) disable iff (!DUT.ARst)
        DUT.CPSelClint && DUT.CPEnable && DUT.CPReadyClint && DUT.CPWrite &&
        DUT.CPSplit && DUT.CPAddr == 16'h4000 |=> $stable(DUT.Clint.TimeCmp))
        else uvm_report_error("CLINT_PAIR", "Partial mtimecmp write reached the comparator");

    // Copies the boot ROM words of the DUT into the ISS and Spike reference tables.
    function automatic bit publish_rom ();
        riscv_iss_pkg::soc_rom_words.delete();
        for (int i = 0; i < ROM_WORDS; i++)
            riscv_iss_pkg::soc_rom_words.push_back(DUT.Rom.rom_word((SOC_ROM_LOG2 - 2)'(i)));
        return 1'b1;
    endfunction:publish_rom

    bit program_dir_set = tb_base_pkg::set_program_dir(PROGRAM_DIR);
    bit rom_published   = publish_rom();

    bind DUT.Core commit_checker #(.MAP(VIRT_MAP), .RESET_VECTOR(SOC_RESET_VECTOR)) ISSChecker
    (
        .*,
        .ValidM(ExMemM.ValidM),
        .MemWriteM(ExMemM.MemWriteM),
        .ALUOutM(ExMemM.ALUOutM),
        .funct3M(ExMemM.funct3M),
        .WriteDataM(ExMemM.WriteDataM),
        .PCPlus4M(ExMemM.PCPlus4M),
        .AmoM(ExMemM.AmoM),
        .FpStoreDataM(ExMemM.FpStoreDataM),
        .ValidW(MemWbW.ValidW),
        .RegWriteW(MemWbW.RegWriteW),
        .RdW(MemWbW.RdW),
        .FPURegWriteW(MemWbW.FPURegWriteW),
        .RdFW(MemWbW.RdFW),
        .FPUOutW(MemWbW.FPUOutW),
        .ExternalInterruptM(Execute.ExternalInterruptM),
        .TimerInterruptM(Execute.TimerInterruptM),
        .SoftwareInterruptM(Execute.SoftwareInterruptM),
        .SExternalInterruptM(Execute.SExternalInterruptM),
        .MTime(Execute.MTimeM),
        .IsCompressedM(ExMemM.IsCompressedM),
        .MepcM(Execute.CSR.Mepc),
        .McauseM(Execute.CSR.Mcause),
        .MtvalM(Execute.CSR.Mtval),
        .SepcM(Execute.CSR.Sepc),
        .ScauseM(Execute.CSR.Scause),
        .StvalM(Execute.CSR.Stval),
        .PrivModeM(Execute.CSR.PrivMode),
        .FflagsM(Execute.CSR.Fflags),
        .MStatusFSM(Execute.CSR.MStatusFS),
        .AtomicStoreM(ExMemM.AmoM && Memory.CacheWriteEnM && Memory.CacheHitC),
        .AtomicStoreDataM(Memory.StoreSrcM),
        .DataWriteM(Memory.CacheWriteEnM && Memory.CacheHitC),
        .DataWriteAddrM(Memory.MemVAddrM),
        .DataWriteDataM(Memory.StoreDataM),
        .DataWriteByteEnM(Memory.ByteEnM),
        .UcValid(Memory.UcDone),
        .UcWrite(Memory.UcPort.IsWrite),
        .UcAddr({{(64-SOC_ADDR_WIDTH){1'b0}}, Memory.UcPort.Addr}),
        .UcRData(Memory.UcRData),
        .UcWData(Memory.UcPort.WData),
        .UcByteEn(Memory.UcPort.ByteEn)
    );

    bind axi_arbiter axi_arbiter_sva ArbiterSva (.*);
    bind axi_arbiter AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) CoreAxiProtocol (.*);
    bind axi_sparse_ram AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DramAxi (.*);
    bind boot_rom AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) RomAxi (.*);
    bind axi_apb_bridge AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) BridgeAxi (.*);
    bind axi_apb_bridge bus_sva #(.NDEV(NDEV), .OFF_W(OFF_W), .DATA_WIDTH(DATA_WIDTH)) BusSva (.*);

    // Queues each UART TX byte of the PClk domain.
    always @(posedge DUT.PClk)
    begin
        if (UartTxValidP)
            TxQueue.push_back(UartTxByteP);
    end

    // Moves one queued UART TX byte per cycle onto the interface in the clk domain.
    always @(posedge clk)
    begin
        intf.UartTxValid <= 1'b0;
        if (TxQueue.size() != 0)
        begin
            intf.UartTxByte  <= TxQueue.pop_front();
            intf.UartTxValid <= 1'b1;
        end
    end

    // Queues each UART RX byte of the clk domain.
    always @(posedge clk)
    begin
        if (intf.UartRxValid)
            RxQueue.push_back(intf.UartRxByte);
    end

    // Moves one queued UART RX byte per PClk cycle into the DUT.
    always @(posedge DUT.PClk)
    begin
        UartRxValidP <= 1'b0;
        if (RxQueue.size() != 0)
        begin
            UartRxByteP  <= RxQueue.pop_front();
            UartRxValidP <= 1'b1;
        end
    end

    // Generates the clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Exposes the core retirement count, PC and privilege mode on the interface.
    always_comb
    begin
        intf.Minstret = DUT.Core.Execute.CSR.Minstret;
        intf.PcM      = 64'(DUT.Core.Execute.PCM);
        intf.Priv     = 2'(DUT.Core.Execute.CSR.PrivMode);
    end

    string image_path;
    // Loads the program image into the DRAM model from the IMAGE plusarg or from binary1.txt.
    initial
    begin
        if ($value$plusargs("IMAGE=%s", image_path))
        begin
            Dram.alloc_dense(SOC_ADDR_WIDTH'(SOC_DRAM_BASE), (2**SOC_DRAM_LOG2) / (FINAL_DATA_WIDTH/8));
            $readmemh(image_path, Dram.dense);
        end
        else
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
    end

    // Registers the interface in the UVM config database and starts the test.
    initial
    begin
        uvm_config_db #(virtual soc_interface)::set(null, "", "INTF", intf);
        run_test("soc_test");
    end

endmodule

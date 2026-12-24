// Used by regress.sh as the Questa top module for the SoC directed tests.
module soc_top
#(
    parameter string PROGRAM_DIR = "",
    parameter int    PCLK_DIV    = shared_pkg::SOC_PCLK_DIV
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import soc_item_pkg::*;
    import soc_test_pkg::*;

    localparam int ROM_WORDS = 2**(SOC_ROM_LOG2 - 2);

    bit clk;

    logic [7:0] UartTxByteP;
    logic       UartTxValidP;
    logic [7:0] UartRxByteP;
    logic       UartRxValidP;
    logic [7:0] TxByteC;
    logic       TxValidC;
    logic [7:0] TxQueue [$];
    logic [7:0] RxQueue [$];
    logic [2:0] DramAWProt;
    logic [2:0] DramARProt;

    soc_interface intf (clk);
    axi_interface #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) dram_bus (clk), dram_tgt (clk);

    clock_interface     clk_intf (clk);
    uart_line_interface line_intf (clk);
    axi_slave_interface mem_intf (clk);
    axi_agent_interface dram_intf (clk, DUT.ARst);
    irq_interface       core_irq_intf (clk);
    irq_interface       plic_irq_intf (DUT.PClk);
    uart_line_interface uart_line_intf (DUT.PClk);
    apb_interface       clint_apb (clk, DUT.ARst);
    apb_interface       plic_apb (DUT.PClk, DUT.PRst);
    apb_interface       uart_apb (DUT.PClk, DUT.PRst);

    riscv_soc #(
        .DATA_WIDTH(FINAL_DATA_WIDTH),
        .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE),
        .PCLK_DIV(PCLK_DIV)
    )
    DUT
    (
        .clk(clk),
        .rtc_i(clk_intf.tick),
        .rst(clk_intf.rst),
        .DramAWAddr(dram_bus.MAWAddr),
        .DramAWLen(dram_bus.MAWLen),
        .DramAWSize(dram_bus.MAWSize),
        .DramAWBurst(dram_bus.MAWBurst),
        .DramAWProt(DramAWProt),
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
        .DramARProt(DramARProt),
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

    // Checks that the DRAM protection attributes stay at unprivileged secure data access.
    a_dram_prot: assert property (@(posedge clk) disable iff (clk_intf.rst !== 1'b1)
                                  DramAWProt == 3'b000 && DramARProt == 3'b000 && $stable(DramAWProt) && $stable(DramARProt))
        else uvm_report_error("SVA_SOC", "DRAM protection attributes changed or are not an unprivileged secure data access");
    // Covers an accepted DRAM read address with the protection attributes.
    a_dram_prot_cover: cover property (@(posedge clk) disable iff (clk_intf.rst !== 1'b1)
                                       dram_bus.MARValid && dram_bus.MARReady && DramARProt == 3'b000);

    axi_random_stall #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) DramStalls
    (
        .clk(clk),
        .m_MAWAddr(dram_bus.MAWAddr),
        .m_MAWLen(dram_bus.MAWLen),
        .m_MAWSize(dram_bus.MAWSize),
        .m_MAWBurst(dram_bus.MAWBurst),
        .m_MAWValid(dram_bus.MAWValid),
        .m_MAWReady(dram_bus.MAWReady),
        .m_MWData(dram_bus.MWData),
        .m_MWStrb(dram_bus.MWStrb),
        .m_MWLast(dram_bus.MWLast),
        .m_MWValid(dram_bus.MWValid),
        .m_MWReady(dram_bus.MWReady),
        .m_MBReady(dram_bus.MBReady),
        .m_MBResp(dram_bus.MBResp),
        .m_MBValid(dram_bus.MBValid),
        .m_MARAddr(dram_bus.MARAddr),
        .m_MARLen(dram_bus.MARLen),
        .m_MARSize(dram_bus.MARSize),
        .m_MARBurst(dram_bus.MARBurst),
        .m_MARValid(dram_bus.MARValid),
        .m_MARReady(dram_bus.MARReady),
        .m_MRReady(dram_bus.MRReady),
        .m_MRRData(dram_bus.MRRData),
        .m_MRRResp(dram_bus.MRRResp),
        .m_MRRLast(dram_bus.MRRLast),
        .m_MRRValid(dram_bus.MRRValid),
        .s_MAWAddr(dram_tgt.MAWAddr),
        .s_MAWLen(dram_tgt.MAWLen),
        .s_MAWSize(dram_tgt.MAWSize),
        .s_MAWBurst(dram_tgt.MAWBurst),
        .s_MAWValid(dram_tgt.MAWValid),
        .s_MAWReady(dram_tgt.MAWReady),
        .s_MWData(dram_tgt.MWData),
        .s_MWStrb(dram_tgt.MWStrb),
        .s_MWLast(dram_tgt.MWLast),
        .s_MWValid(dram_tgt.MWValid),
        .s_MWReady(dram_tgt.MWReady),
        .s_MBReady(dram_tgt.MBReady),
        .s_MBResp(dram_tgt.MBResp),
        .s_MBValid(dram_tgt.MBValid),
        .s_MARAddr(dram_tgt.MARAddr),
        .s_MARLen(dram_tgt.MARLen),
        .s_MARSize(dram_tgt.MARSize),
        .s_MARBurst(dram_tgt.MARBurst),
        .s_MARValid(dram_tgt.MARValid),
        .s_MARReady(dram_tgt.MARReady),
        .s_MRReady(dram_tgt.MRReady),
        .s_MRRData(dram_tgt.MRRData),
        .s_MRRResp(dram_tgt.MRRResp),
        .s_MRRLast(dram_tgt.MRRLast),
        .s_MRRValid(dram_tgt.MRRValid)
    );

    axi_sparse_ram #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE)) Dram
    (
        .clk(clk),
        .rst(clk_intf.rst),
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

    // Drives the DRAM bus reset from the interface reset.
    always_comb
    begin
        dram_bus.rst = clk_intf.rst;
        dram_tgt.rst = clk_intf.rst;
    end

    // Copies the memory behaviour of the control agent into the stall shim and the memory model.
    always_comb
    begin
        DramStalls.stall_pct = mem_intf.StallPct;
        Dram.err_on          = mem_intf.ErrOn;
        Dram.err_base        = mem_intf.ErrBase;
        Dram.err_last        = mem_intf.ErrLast;
        Dram.err_resp        = mem_intf.ErrResp;
    end

    assign dram_intf.MAWAddr = dram_bus.MAWAddr;
    assign dram_intf.MAWLen = dram_bus.MAWLen;
    assign dram_intf.MAWSize = dram_bus.MAWSize;
    assign dram_intf.MAWBurst = dram_bus.MAWBurst;
    assign dram_intf.MAWValid = dram_bus.MAWValid;
    assign dram_intf.MAWReady = dram_bus.MAWReady;
    assign dram_intf.MWData = dram_bus.MWData;
    assign dram_intf.MWStrb = dram_bus.MWStrb;
    assign dram_intf.MWLast = dram_bus.MWLast;
    assign dram_intf.MWValid = dram_bus.MWValid;
    assign dram_intf.MWReady = dram_bus.MWReady;
    assign dram_intf.MBReady = dram_bus.MBReady;
    assign dram_intf.MBResp = dram_bus.MBResp;
    assign dram_intf.MBValid = dram_bus.MBValid;
    assign dram_intf.MARAddr = dram_bus.MARAddr;
    assign dram_intf.MARLen = dram_bus.MARLen;
    assign dram_intf.MARSize = dram_bus.MARSize;
    assign dram_intf.MARBurst = dram_bus.MARBurst;
    assign dram_intf.MARValid = dram_bus.MARValid;
    assign dram_intf.MARReady = dram_bus.MARReady;
    assign dram_intf.MRReady = dram_bus.MRReady;
    assign dram_intf.MRRData = dram_bus.MRRData;
    assign dram_intf.MRRResp = dram_bus.MRRResp;
    assign dram_intf.MRRLast = dram_bus.MRRLast;
    assign dram_intf.MRRValid = dram_bus.MRRValid;

    assign core_irq_intf.Lines = 32'({DUT.SExtIrq, DUT.MExtIrq, DUT.MTimerIrq, DUT.MSoftIrq});
    assign plic_irq_intf.Lines = 32'({DUT.IrqSources, 1'b0});
    assign line_intf.TxByte = TxByteC;
    assign line_intf.TxValid = TxValidC;
    assign uart_line_intf.RxByte = UartRxByteP;
    assign uart_line_intf.RxValid = UartRxValidP;
    assign uart_line_intf.TxByte = UartTxByteP;
    assign uart_line_intf.TxValid = UartTxValidP;

    assign clint_apb.PSel = DUT.CPSelClint;
    assign clint_apb.PEnable = DUT.CPEnable;
    assign clint_apb.PWrite = DUT.CPWrite;
    assign clint_apb.PAddr = 32'(DUT.CPAddr);
    assign clint_apb.PWData = DUT.CPWData;
    assign clint_apb.PStrb = DUT.CPStrb;
    assign clint_apb.PAUser = DUT.CPSplit;
    assign clint_apb.PRData = DUT.CPRDataClint;
    assign clint_apb.PReady = DUT.CPReadyClint;
    assign clint_apb.PSlvErr = DUT.CPSlvErrClint;
    assign plic_apb.PSel = DUT.PSelPlic;
    assign plic_apb.PEnable = DUT.PEnable;
    assign plic_apb.PWrite = DUT.PWrite;
    assign plic_apb.PAddr = 32'(DUT.PAddr);
    assign plic_apb.PWData = DUT.PWData;
    assign plic_apb.PStrb = DUT.PStrb;
    assign plic_apb.PAUser = DUT.PSplit;
    assign plic_apb.PRData = DUT.PRDataPlic;
    assign plic_apb.PReady = DUT.PReadyPlic;
    assign plic_apb.PSlvErr = DUT.PSlvErrPlic;
    assign uart_apb.PSel = DUT.PSelUart;
    assign uart_apb.PEnable = DUT.PEnable;
    assign uart_apb.PWrite = DUT.PWrite;
    assign uart_apb.PAddr = 32'(DUT.PAddr);
    assign uart_apb.PWData = DUT.PWData;
    assign uart_apb.PStrb = DUT.PStrb;
    assign uart_apb.PAUser = DUT.PSplit;
    assign uart_apb.PRData = DUT.PRDataUart;
    assign uart_apb.PReady = DUT.PReadyUart;
    assign uart_apb.PSlvErr = DUT.PSlvErrUart;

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

    if (FINAL_DATA_WIDTH == 64)
    begin : g_wide
        // A staged low compare write must never expose a partial deadline to MTIP.
        a_snap_write: assert property (@(posedge clk) disable iff (!DUT.ARst)
            DUT.CPSelClint && DUT.CPEnable && DUT.CPReadyClint && DUT.CPWrite &&
            DUT.CPSplit && DUT.CPAddr == 16'h4000 |=> $stable(DUT.Clint.TimeCmp))
            else uvm_report_error("CLINT_PAIR", "Partial mtimecmp write reached the comparator");
        // Covers a staged split write to the low compare word.
        a_snap_write_cover: cover property (@(posedge clk) disable iff (!DUT.ARst)
            DUT.CPSelClint && DUT.CPEnable && DUT.CPReadyClint && DUT.CPWrite && DUT.CPSplit && DUT.CPAddr == 16'h4000);
    end : g_wide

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

    bind riscv_soc soc_sva SocSva (.*, .IMARValid(Core.IMARValid), .IMARAddr(Core.IMARAddr), .UcReq(Core.Memory.UcReq), .AmoM(Core.ExMemM.AmoM),
        .UcAddr(SOC_ADDR_WIDTH'(Core.Memory.PAddrM)), .UcSize(Core.ExMemM.funct3M[1:0]),
        .UcRead(Core.Memory.UncachedM && Core.ExMemM.MemReadM), .RefillI(Core.Memory.RefillI),
        .DARValid(Core.Memory.MARValid), .DARReady(Core.Memory.MARReady), .DARAddr(SOC_ADDR_WIDTH'(Core.Memory.MARAddr)),
        .DAWValid(Core.Memory.MAWValid), .DAWReady(Core.Memory.MAWReady), .DAWAddr(SOC_ADDR_WIDTH'(Core.Memory.MAWAddr)),
        .DRDone(Core.Memory.MRRValid && Core.Memory.MRReady && Core.Memory.MRRLast),
        .DBDone(Core.Memory.MBValid && Core.Memory.MBReady),
        .EcallTrap(Core.TrapTakenM && !Core.Execute.CSR.InterruptPending && Core.Execute.CSR.ExceptionCause[4:2] == 3'b010),
        .FaultM(Core.TrapTakenM && !Core.Execute.CSR.InterruptPending), .CauseM(Core.Execute.CSR.ExceptionCause[4:0]));
    bind clint clint_interface Tap (.*);
    bind plic plic_interface Tap (.*);
    bind uart_16550 uart_interface Tap (.*);
    bind axi_arbiter axi_arbiter_sva ArbiterSva (.*);
    bind axi_arbiter AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) CoreAxiProtocol (.*);
    bind axi_sparse_ram AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) DramAxi (.*);
    bind boot_rom AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) RomAxi (.*);
    bind axi_apb_bridge AXI_Assertions #(DATA_WIDTH, ADDR_WIDTH, AXI_SIZE) BridgeAxi (.*);
    bind axi_apb_bridge bus_sva #(.NDEV(NDEV), .OFF_W(OFF_W), .DATA_WIDTH(DATA_WIDTH)) BusSva (.*);

    // Queues each UART TX byte of the PClk domain and drops the queue at reset.
    always @(posedge DUT.PClk)
    begin
        if (!DUT.PRst)
            TxQueue.delete();
        else if (UartTxValidP)
            TxQueue.push_back(UartTxByteP);
    end

    // Moves one queued UART TX byte per cycle onto the line interface in the clk domain.
    always @(posedge clk)
    begin
        TxValidC <= 1'b0;
        if (DUT.ARst && TxQueue.size() != 0)
        begin
            TxByteC  <= TxQueue.pop_front();
            TxValidC <= 1'b1;
        end
    end

    // Queues each UART RX byte of the clk domain and drops the queue at reset.
    always @(posedge clk)
    begin
        if (!DUT.ARst)
            RxQueue.delete();
        else if (line_intf.RxValid)
            RxQueue.push_back(line_intf.RxByte);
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

    // Exposes the interrupt levels, the finisher and the instruction that commits in M to the tap.
    always_comb
    begin
        intf.rst       = DUT.ARst;
        intf.TxByte    = TxByteC;
        intf.TxValid   = TxValidC;
        intf.Levels    = {DUT.IrqSources[UART_PLIC_SOURCE], DUT.SExtIrq, DUT.MExtIrq, DUT.MTimerIrq, DUT.MSoftIrq};
        intf.Minstret  = DUT.Core.Execute.CSR.Minstret;
        intf.Commit    = DUT.Core.ExMemM.ValidM && !DUT.Core.StallM;
        intf.PcM       = 64'(DUT.Core.Execute.PCM);
        intf.Addr      = 64'(DUT.Core.Memory.PAddrM);
        intf.Size      = 4'd1 << DUT.Core.ExMemM.funct3M[1:0];
        intf.WData     = DUT.Core.ExMemM.WriteDataM[31:0];
        intf.Priv      = DUT.Core.PrivMode;
        intf.DataMode  = DUT.Core.DataMode;
        intf.Trap      = DUT.Core.TrapTakenM;
        intf.Interrupt = DUT.Core.Execute.CSR.InterruptPending;
        intf.ToS       = DUT.Core.Execute.CSR.ToS;
        intf.Cause     = DUT.Core.Execute.CSR.ExceptionCause[4:0];
        if (DUT.Core.Execute.CSR.InterruptPending)
            intf.Cause = DUT.Core.Execute.CSR.InterruptCause[4:0];
        intf.StatusBits = {DUT.Core.MStatusSUM, DUT.Core.MStatusMXR, DUT.Core.Execute.CSR.MStatusMPRV,
                           DUT.Core.Execute.CSR.MStatusTVM, DUT.Core.Execute.CSR.MStatusTSR, DUT.Core.Execute.CSR.MStatusTW};
        intf.Access    = A_NONE;
        if (DUT.Core.ExMemM.AmoM && DUT.Core.ExMemM.AmoOpM == AMO_LR)
            intf.Access = A_LR;
        else if (DUT.Core.ExMemM.AmoM && DUT.Core.ExMemM.AmoOpM == AMO_SC)
            intf.Access = A_SC;
        else if (DUT.Core.ExMemM.AmoM)
            intf.Access = A_AMO;
        else if (DUT.Core.ExMemM.MemWriteM)
            intf.Access = A_STORE;
        else if (DUT.Core.ExMemM.MemReadM)
            intf.Access = A_LOAD;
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
        uvm_config_db #(int)::set(null, "", "PCLK_DIV", PCLK_DIV);
        uvm_config_db #(virtual soc_interface)::set(null, "", "INTF", intf);
        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual uart_line_interface)::set(null, "uvm_test_top.env", "LINE_INTF", line_intf);
        uvm_config_db #(virtual axi_slave_interface)::set(null, "", "MEM_INTF", mem_intf);
        uvm_config_db #(virtual axi_agent_interface)::set(null, "", "DRAM_INTF", dram_intf);
        uvm_config_db #(virtual irq_interface)::set(null, "", "CORE_IRQ_INTF", core_irq_intf);
        uvm_config_db #(virtual clint_interface)::set(null, "", "CLINT_INTF", DUT.Clint.Tap);
        uvm_config_db #(virtual plic_interface)::set(null, "", "PLIC_INTF", DUT.Plic.Tap);
        uvm_config_db #(virtual uart_interface)::set(null, "", "UART_INTF", DUT.Uart.Tap);
        uvm_config_db #(virtual apb_interface)::set(null, "uvm_test_top.env.clint", "APB_INTF", clint_apb);
        uvm_config_db #(virtual apb_interface)::set(null, "uvm_test_top.env.plic", "APB_INTF", plic_apb);
        uvm_config_db #(virtual apb_interface)::set(null, "uvm_test_top.env.uart", "APB_INTF", uart_apb);
        uvm_config_db #(virtual irq_interface)::set(null, "uvm_test_top.env.plic", "IRQ_INTF", plic_irq_intf);
        uvm_config_db #(virtual uart_line_interface)::set(null, "uvm_test_top.env.uart", "LINE_INTF", uart_line_intf);
        run_test("soc_test");
    end

endmodule

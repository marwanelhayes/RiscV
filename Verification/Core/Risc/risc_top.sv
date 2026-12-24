// Used by the simulator as the top-level testbench.
module risc_top
#(
    parameter string PROGRAM_DIR = ""
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import risc_test_pkg::*;

    bit clk;


    clock_interface clk_intf (clk);
    irq_interface irq_intf (clk);
    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) iaxi_intf (clk);
    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) daxi_intf (clk);
    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) core_bus (clk);

    logic [63:0] MTime;
    // Advances the machine timer each cycle after reset.
    always_ff @(posedge clk or negedge clk_intf.rst)
        if(!clk_intf.rst)
            MTime <= 64'h0000_0000_FFFF_FF00;
        else
            MTime <= MTime + 64'd1;


    riscv_processor #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH), .STAGES(FINAL_FPU_STAGES),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES), .CACHE_WAY(CACHE_WAY), .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .ICACHE_READ_ONLY(ICACHE_READ_ONLY), .DCACHE_READ_ONLY(DCACHE_READ_ONLY), .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .PMA_MAP(BENCH_MAP), .RESET_VECTOR(BENCH_RESET_VECTOR)) 
    DUT 
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .ExternalInterrupt(irq_intf.Lines[2]),
        .TimerInterrupt(irq_intf.Lines[1]),
        .SoftwareInterrupt(irq_intf.Lines[0]),
        .SExternalInterrupt(irq_intf.Lines[3]),
        .MTime(MTime),
        .MAWAddr(core_bus.MAWAddr),
        .MAWLen(core_bus.MAWLen),
        .MAWSize(core_bus.MAWSize),
        .MAWBurst(core_bus.MAWBurst),
        .MAWValid(core_bus.MAWValid),
        .MAWReady(core_bus.MAWReady),
        .MWData(core_bus.MWData),
        .MWStrb(core_bus.MWStrb),
        .MWLast(core_bus.MWLast),
        .MWValid(core_bus.MWValid),
        .MWReady(core_bus.MWReady),
        .MBReady(core_bus.MBReady),
        .MBResp(core_bus.MBResp),
        .MBValid(core_bus.MBValid),
        .MARAddr(core_bus.MARAddr),
        .MARLen(core_bus.MARLen),
        .MARSize(core_bus.MARSize),
        .MARBurst(core_bus.MARBurst),
        .MARValid(core_bus.MARValid),
        .MARReady(core_bus.MARReady),
        .MRReady(core_bus.MRReady),
        .MRRData(core_bus.MRRData),
        .MRRResp(core_bus.MRRResp),
        .MRRLast(core_bus.MRRLast),
        .MRRValid(core_bus.MRRValid)
    );

    bit program_dir_set = tb_base_pkg::set_program_dir(PROGRAM_DIR);

    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) ram_bus (clk);
    axi_random_stall #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) BusStalls
    (
        .clk(clk),
        .m_MAWAddr(core_bus.MAWAddr), .s_MAWAddr(ram_bus.MAWAddr),
        .m_MAWLen(core_bus.MAWLen), .s_MAWLen(ram_bus.MAWLen),
        .m_MAWSize(core_bus.MAWSize), .s_MAWSize(ram_bus.MAWSize),
        .m_MAWBurst(core_bus.MAWBurst), .s_MAWBurst(ram_bus.MAWBurst),
        .m_MAWValid(core_bus.MAWValid), .s_MAWValid(ram_bus.MAWValid),
        .m_MAWReady(core_bus.MAWReady), .s_MAWReady(ram_bus.MAWReady),
        .m_MWData(core_bus.MWData), .s_MWData(ram_bus.MWData),
        .m_MWStrb(core_bus.MWStrb), .s_MWStrb(ram_bus.MWStrb),
        .m_MWLast(core_bus.MWLast), .s_MWLast(ram_bus.MWLast),
        .m_MWValid(core_bus.MWValid), .s_MWValid(ram_bus.MWValid),
        .m_MWReady(core_bus.MWReady), .s_MWReady(ram_bus.MWReady),
        .m_MBReady(core_bus.MBReady), .s_MBReady(ram_bus.MBReady),
        .m_MBResp(core_bus.MBResp), .s_MBResp(ram_bus.MBResp),
        .m_MBValid(core_bus.MBValid), .s_MBValid(ram_bus.MBValid),
        .m_MARAddr(core_bus.MARAddr), .s_MARAddr(ram_bus.MARAddr),
        .m_MARLen(core_bus.MARLen), .s_MARLen(ram_bus.MARLen),
        .m_MARSize(core_bus.MARSize), .s_MARSize(ram_bus.MARSize),
        .m_MARBurst(core_bus.MARBurst), .s_MARBurst(ram_bus.MARBurst),
        .m_MARValid(core_bus.MARValid), .s_MARValid(ram_bus.MARValid),
        .m_MARReady(core_bus.MARReady), .s_MARReady(ram_bus.MARReady),
        .m_MRReady(core_bus.MRReady), .s_MRReady(ram_bus.MRReady),
        .m_MRRData(core_bus.MRRData), .s_MRRData(ram_bus.MRRData),
        .m_MRRResp(core_bus.MRRResp), .s_MRRResp(ram_bus.MRRResp),
        .m_MRRLast(core_bus.MRRLast), .s_MRRLast(ram_bus.MRRLast),
        .m_MRRValid(core_bus.MRRValid), .s_MRRValid(ram_bus.MRRValid)
    );

    risc_data_memory #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) DataMem
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .MAWAddr(ram_bus.MAWAddr),
        .MAWLen(ram_bus.MAWLen),
        .MAWSize(ram_bus.MAWSize),
        .MAWBurst(ram_bus.MAWBurst),
        .MAWValid(ram_bus.MAWValid),
        .MAWReady(ram_bus.MAWReady),
        .MWData(ram_bus.MWData),
        .MWStrb(ram_bus.MWStrb),
        .MWLast(ram_bus.MWLast),
        .MWValid(ram_bus.MWValid),
        .MWReady(ram_bus.MWReady),
        .MBReady(ram_bus.MBReady),
        .MBResp(ram_bus.MBResp),
        .MBValid(ram_bus.MBValid),
        .MARAddr(ram_bus.MARAddr),
        .MARLen(ram_bus.MARLen),
        .MARSize(ram_bus.MARSize),
        .MARBurst(ram_bus.MARBurst),
        .MARValid(ram_bus.MARValid),
        .MARReady(ram_bus.MARReady),
        .MRReady(ram_bus.MRReady),
        .MRRData(ram_bus.MRRData),
        .MRRResp(ram_bus.MRRResp),
        .MRRLast(ram_bus.MRRLast),
        .MRRValid(ram_bus.MRRValid)
    );

    assign iaxi_intf.MARAddr = DUT.IMARAddr;
    assign iaxi_intf.MARLen = DUT.IMARLen;
    assign iaxi_intf.MARSize = DUT.IMARSize;
    assign iaxi_intf.MARBurst = DUT.IMARBurst;
    assign iaxi_intf.MARValid = DUT.IMARValid;
    assign iaxi_intf.MARReady = DUT.IMARReady;
    assign iaxi_intf.MRReady = DUT.IMRReady;
    assign iaxi_intf.MRRData = DUT.IMRRData;
    assign iaxi_intf.MRRResp = DUT.IMRRResp;
    assign iaxi_intf.MRRLast = DUT.IMRRLast;
    assign iaxi_intf.MRRValid = DUT.IMRRValid;
    assign iaxi_intf.MAWAddr = DUT.IMAWAddr;
    assign iaxi_intf.MAWLen = DUT.IMAWLen;
    assign iaxi_intf.MAWSize = DUT.IMAWSize;
    assign iaxi_intf.MAWBurst = DUT.IMAWBurst;
    assign iaxi_intf.MAWValid = DUT.IMAWValid;
    assign iaxi_intf.MAWReady = DUT.IMAWReady;
    assign iaxi_intf.MWData = DUT.IMWData;
    assign iaxi_intf.MWStrb = DUT.IMWStrb;
    assign iaxi_intf.MWLast = DUT.IMWLast;
    assign iaxi_intf.MWValid = DUT.IMWValid;
    assign iaxi_intf.MWReady = DUT.IMWReady;
    assign iaxi_intf.MBReady = DUT.IMBReady;
    assign iaxi_intf.MBResp = DUT.IMBResp;
    assign iaxi_intf.MBValid = DUT.IMBValid;
    assign daxi_intf.MARAddr = DUT.DMARAddr;
    assign daxi_intf.MARLen = DUT.DMARLen;
    assign daxi_intf.MARSize = DUT.DMARSize;
    assign daxi_intf.MARBurst = DUT.DMARBurst;
    assign daxi_intf.MARValid = DUT.DMARValid;
    assign daxi_intf.MARReady = DUT.DMARReady;
    assign daxi_intf.MRReady = DUT.DMRReady;
    assign daxi_intf.MRRData = DUT.DMRRData;
    assign daxi_intf.MRRResp = DUT.DMRRResp;
    assign daxi_intf.MRRLast = DUT.DMRRLast;
    assign daxi_intf.MRRValid = DUT.DMRRValid;
    assign daxi_intf.MAWAddr = DUT.DMAWAddr;
    assign daxi_intf.MAWLen = DUT.DMAWLen;
    assign daxi_intf.MAWSize = DUT.DMAWSize;
    assign daxi_intf.MAWBurst = DUT.DMAWBurst;
    assign daxi_intf.MAWValid = DUT.DMAWValid;
    assign daxi_intf.MAWReady = DUT.DMAWReady;
    assign daxi_intf.MWData = DUT.DMWData;
    assign daxi_intf.MWStrb = DUT.DMWStrb;
    assign daxi_intf.MWLast = DUT.DMWLast;
    assign daxi_intf.MWValid = DUT.DMWValid;
    assign daxi_intf.MWReady = DUT.DMWReady;
    assign daxi_intf.MBReady = DUT.DMBReady;
    assign daxi_intf.MBResp = DUT.DMBResp;
    assign daxi_intf.MBValid = DUT.DMBValid;

    // Copies the reset into the AXI interfaces.
    always_comb
    begin
        iaxi_intf.rst = clk_intf.rst;
        daxi_intf.rst = clk_intf.rst;
    end

    bind DUT.Fetch fetch_wr Fetch_bind
    (
        .*
    );
    
    bind DUT.Decode decode_wr DecodeBind
    (
        .*
    );
    

    bind DUT.Execute execute_wr ExecuteBind
    (
        .*
    );
    
    bind DUT.Execute.FPU flp_wr FPU_bind
    (
        .*
    );

    bind DUT.Execute.CSR csr_wr CSR_bind
    (
        .*
    );

    bind DUT.Memory memory_wr MemBind
    (
        .*
    );

    bind DUT.WriteBack wb_wr WritebackBind
    (
        .*
    );

    bind DUT commit_checker ISSChecker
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
        .AtomicStoreM(ExMemM.AmoM &&Memory.CacheWriteEnM && Memory.CacheHitC),
        .AtomicStoreDataM(Memory.StoreSrcM),
        .DataWriteM(Memory.CacheWriteEnM && Memory.CacheHitC),
        .DataWriteAddrM(Memory.MemVAddrM),
        .DataWriteDataM(Memory.StoreDataM),
        .DataWriteByteEnM(Memory.ByteEnM)
    );

    bind DUT.Hazard hazard_wr HazardBind
    (        
        .*
    );
    

    bind fetch_stage   fetch_sva   FetchSva   (.*);
    bind decode_stage  decode_sva  DecodeSva  (.*);
    bind execute_stage execute_sva ExecuteSva
    (
        .ValidE(IdExE.ValidE),
        .RdE(IdExE.RdE),
        .RegWriteE(IdExE.RegWriteE),
        .MemWriteE(IdExE.MemWriteE),
        .MemReadE(IdExE.MemReadE),
        .AmoE(IdExE.AmoE),
        .IllegaleInstructionE(IdExE.IllegaleInstructionE),
        .FpLoadE(IdExE.FpLoadE),
        .FpStoreE(IdExE.FpStoreE),
        .FetchExcE(IdExE.FetchExcE),
        .AmoOpE(IdExE.AmoOpE),
        .funct3E(IdExE.funct3E),
        .ValidM(ExMemM.ValidM),
        .RdM(ExMemM.RdM),
        .RegWriteM(ExMemM.RegWriteM),
        .MemWriteM(ExMemM.MemWriteM),
        .MemReadM(ExMemM.MemReadM),
        .FPURegWriteM(ExMemM.FPURegWriteM),
        .ALUOutM(ExMemM.ALUOutM),
        .AmoM(ExMemM.AmoM),
        .AmoOpM(ExMemM.AmoOpM),
        .FpuIssue(FPU.valid),
        .DivIssue(DIVIDER.start),
        .*
    );
    bind memory_stage  memory_sva  MemorySva
    (
        .*,
        .ValidM(ExMemM.ValidM),
        .FenceIM(ExMemM.FenceIM),
        .RegWriteM(ExMemM.RegWriteM),
        .MemWriteM(ExMemM.MemWriteM),
        .MemReadM(ExMemM.MemReadM),
        .AmoM(ExMemM.AmoM),
        .AmoOpM(ExMemM.AmoOpM),
        .ALUOutM(ExMemM.ALUOutM),
        .WriteDataM(ExMemM.WriteDataM),
        .RdM(ExMemM.RdM),
        .funct3M(ExMemM.funct3M),
        .FpLoadM(ExMemM.FpLoadM),
        .ValidW(MemWbW.ValidW),
        .ReadDataW(MemWbW.ReadDataW),
        .RegWriteW(MemWbW.RegWriteW),
        .RdW(MemWbW.RdW),
        .ALUOutW(MemWbW.ALUOutW),
        .FPUOutW(MemWbW.FPUOutW),
        .FPURegWriteW(MemWbW.FPURegWriteW)
    );
    bind wb_stage      wb_sva      WbSva      (.*);
    bind hazard_unit   hazard_sva  HazardSva  (.*);
    bind risc_fpu fpu_sva #(.WIDTH(WIDTH)) FpuSva (.*);
    bind csr_file csr_sva CsrSva (.*);
    bind tlb tlb_sva #(.ENTRIES(ENTRIES)) TlbSva (.*);
    bind ptw ptw_sva PtwSva (.*);
    bind pmp pmp_sva #(.ENTRIES(ENTRIES)) PmpSva (.*);
    bind axi_arbiter axi_arbiter_sva ArbiterSva (.*);
    bind axi_arbiter AXI_Assertions #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) CoreAxiProtocol (.*);
    bind cache cache_sva #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .TOTAL_LINES(TOTAL_LINES), .WAY(WAY), .LINE_WORDS(LINE_WORDS)) CacheSva (.*);

    // The CSR commit flag must match an advancing M-stage instruction.
    a_csr_commit: assert property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.Execute.CSR.Commit == (DUT.ExMemM.ValidM && !DUT.StallM))
        else uvm_report_error("SVA_COMMIT", "CSR commit differs from the advancing M instruction");
    // Covers a CSR commit of the advancing M instruction.
    a_csr_commit_cover: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.Execute.CSR.Commit && DUT.ExMemM.ValidM && !DUT.StallM);

    // A FENCE.I start must squash the younger instructions in decode and execute.
    a_fence_issue: assert property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIStartE |=> DUT.ExMemM.FenceIM && !DUT.IfIdD.ValidD && !DUT.IdExE.ValidE)
        else uvm_report_error("SVA_FENCE_I", "FENCE.I did not squash younger instructions on issue");
    // Covers a FENCE.I that starts and reaches M.
    a_fence_issue_cover: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIStartE ##1 DUT.ExMemM.FenceIM);
    // While FENCE.I cache maintenance is busy, the pipeline must not advance or fetch.
    a_fence_wait: assert property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIBusyM |-> DUT.StallW && !DUT.IdExE.ValidE && !DUT.Fetch.ICache.CPUReadEn)
        else uvm_report_error("SVA_FENCE_I", "Pipeline advanced or fetched during cache maintenance");
    // Covers a pipeline stalled by FENCE.I maintenance.
    a_fence_wait_cover: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIBusyM && DUT.StallW);
    // The I-cache invalidation must follow the D-cache write-back.
    a_fence_invalidate: assert property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.CPUInvalidateAll |-> DUT.Memory.CPUFlushDone && DUT.FenceIBusyM)
        else uvm_report_error("SVA_FENCE_I", "I-cache invalidated before D-cache write-back completed");
    // Covers an I-cache invalidation after the D-cache write-back.
    a_fence_invalidate_cover: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.CPUInvalidateAll && DUT.Memory.CPUFlushDone);
    // After FENCE.I completes, fetch restarts at PC+4.
    a_fence_restart: assert property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIRestartM |-> DUT.ExMemM.FenceIM && DUT.CPUInvalidateDone && !DUT.StallW ##1
        DUT.PCF == $past(DUT.ExMemM.PCPlus4M) && DUT.MemWbW.ValidW && !DUT.ExMemM.ValidM)
        else uvm_report_error("SVA_FENCE_I", "FENCE.I did not complete and restart fetch at PC+4");
    // Cover: FENCE.I restart reaches the next fetch PC.
    a_fence_restart_cover: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FenceIRestartM ##1 DUT.PCF == $past(DUT.ExMemM.PCPlus4M));

    localparam logic [31:0] RESET_REQUEST = 32'h5E5E_7E57;
    localparam int          RESET_LIMIT   = 40;
    int                     ResetPulses;

    // Pulses reset a random time after a program stores the request word, up to the pulse limit.
    always @(posedge clk)
        if((ResetPulses < RESET_LIMIT) && (clk_intf.rst === 1'b1) && DUT.Memory.CacheWriteEnM &&
           DUT.Memory.CacheHitC && (DUT.Memory.StoreDataM[31:0] == RESET_REQUEST))
        begin
            ResetPulses++;
            repeat($urandom_range(1, 3000)) @(posedge clk);
            clk_intf.initialize();
        end

    localparam logic [31:0] IRQ_REQUEST = 32'h5E5E_1299;

    // Tells the test that the program asks for interrupt pulses.
    always @(posedge clk)
        if((clk_intf.rst === 1'b1) && DUT.Memory.CacheWriteEnM && DUT.Memory.CacheHitC &&
           (DUT.Memory.StoreDataM[31:0] == IRQ_REQUEST))
            uvm_event_pool::get_global("IRQ_REQUEST").trigger();

    // Covers a dropped page fault of a wrong-path instruction fetch.
    c_fetch_walk_page_fault: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FaultI && DUT.FaultClearI && !DUT.FaultAccI);
    // Covers a dropped access fault of a wrong-path instruction fetch.
    c_fetch_walk_access_fault: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.FaultAccI && DUT.FaultClearI);
    // Covers an interrupt taken at the second fetch of a straddling instruction.
    c_irq_second_half: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.TrapTakenM && DUT.Execute.IrqPendingM && DUT.Fetch.HiFetchF);
    // Covers an interrupt taken while the second half has a fetch fault.
    c_irq_second_half_fault: cover property (@(posedge clk) disable iff ($sampled(clk_intf.rst) !== 1'b1)
        DUT.TrapTakenM && DUT.Execute.IrqPendingM && DUT.Fetch.HiFetchF && DUT.Fetch.FetchExcF);

    // Reset drops every pending register write and the reservation.
    a_reset_drops: assert property (@(posedge clk)
        ($sampled(clk_intf.rst) === 1'b0) |-> !DUT.ExMemM.ValidM && !DUT.MemWbW.ValidW &&
        !DUT.MemWbW.RegWriteW && !DUT.MemWbW.FPURegWriteW && !DUT.Memory.ResValid)
        else uvm_report_error("SVA_RESET", "state survived reset");
    // Covers a cycle in reset.
    a_reset_drops_cover: cover property (@(posedge clk) $sampled(clk_intf.rst) === 1'b0);
    // Covers a reset during a D-cache refill.
    c_reset_refill: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Memory.DCache.state == AXI_RD_DATA));
    // Covers a reset during a D-cache write-back.
    c_reset_writeback: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Memory.DCache.state == AXI_WR_DATA));
    // Covers a reset during a page-table walk.
    c_reset_walk: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Memory.PTWBusy));
    // Covers a reset during a FENCE.I.
    c_reset_fencei: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.FenceIBusyM));
    // Covers a reset during a running FPU operation.
    c_reset_fpu: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Execute.FPUBusyE));
    // Covers a reset in S mode.
    c_reset_s_mode: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Execute.CSR.PrivMode == 2'b01));
    // Covers a reset in U mode.
    c_reset_u_mode: cover property (@(posedge clk) $fell(clk_intf.rst) && $past(DUT.Execute.CSR.PrivMode == 2'b00));

    // Generates the clock.
    initial 
    begin
        clk = 0;
        forever 
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Loads the program image into data memory.
    initial
    begin
        localparam int PER_WORD = FINAL_DATA_WIDTH / INSTR_WIDTH;
        bit [INSTR_WIDTH-1:0] image [2**(FINAL_ADDR_WIDTH-2)];
        int fd;
        #1;
        $readmemb(tb_base_pkg::program_file("binary1.txt"), image);
        foreach (image[i])
            DataMem.mem[i/PER_WORD][INSTR_WIDTH*(i%PER_WORD) +: INSTR_WIDTH] = image[i];
        fd = $fopen(tb_base_pkg::program_file("dmem.hex"), "r");
        if(fd != 0)
        begin
            $fclose(fd);
            $readmemh(tb_base_pkg::program_file("dmem.hex"), DataMem.mem);
        end
    end

    // Publishes the interfaces in the configuration database and starts the test.
    initial
    begin
        uvm_config_db #(virtual clock_interface)::set(null,"","CLK_INTF",clk_intf);
        uvm_config_db #(virtual irq_interface)::set(null,"","IRQ_INTF",irq_intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"","AXI_INTF",daxi_intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"uvm_test_top.FetchEnvironment.predictor","I_AXI",iaxi_intf);
        run_test("risc_test");
    end

endmodule

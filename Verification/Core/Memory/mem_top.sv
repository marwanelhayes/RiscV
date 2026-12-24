// Used by the memory simulation flow as the top-level module.
module mem_top
#(
    parameter int WAY = shared_pkg::CACHE_WAY
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import pipe_pkg::*;
    import mem_test_pkg::*;
    import mem_item_pkg::CASES;

    bit clk;

    mem_interface intf (clk);

    logic [PMP_ADDR_W:0] PmpNapotMask [PMP_ENTRIES];
    // Derives the NAPOT mask of each PMP entry from its address register.
    always_comb
    begin
        for (int i = 0; i < PMP_ENTRIES; i++)
        begin
            PmpNapotMask[i] = ~({1'b0, intf.PmpAddr[i]} ^ ({1'b0, intf.PmpAddr[i]} + 1'b1));
        end
    end

    localparam pma_map_t PMA_MAP = '{MemBase: BENCH_MAP.MemBase, MemLog2: BENCH_MAP.MemLog2,
                                     RomBase: BENCH_MAP.RomBase, RomLog2: BENCH_MAP.RomLog2,
                                     IoBase:  mem_item_pkg::IO_BASE, IoLimit: mem_item_pkg::IO_LIMIT};

    bit   fencei_en;
    logic FenceIM, FenceIBusyM, InvalidateAll, InvalidateDone;
    // Reads the MEM_FENCEI plusarg to enable fence.i stress.
    initial fencei_en = $test$plusargs("MEM_FENCEI");
    assign FenceIM = (fencei_en || intf.TrapPendingM || intf.FenceReq) && !intf.MemReadM && !intf.MemWriteM && !intf.AmoM &&
                     (intf.ALUOutM[4:0] == 5'd0);
    exmem_t ExMemM;
    memwb_t MemWbW;
    // Builds the EX/MEM register from the interface signals and copies the MEM/WB register back to them.
    always_comb
    begin
        ExMemM                = EXMEM_RESET;
        ExMemM.ValidM         = intf.ValidM;
        ExMemM.FenceIM        = FenceIM;
        ExMemM.RegWriteM      = intf.RegWriteM;
        ExMemM.SelectorM      = intf.SelectorM;
        ExMemM.MemWriteM      = intf.MemWriteM;
        ExMemM.MemReadM       = intf.MemReadM;
        ExMemM.AmoM           = intf.AmoM;
        ExMemM.AmoOpM         = intf.AmoOpM;
        ExMemM.ALUOutM        = intf.ALUOutM;
        ExMemM.WriteDataM     = intf.WriteDataM;
        ExMemM.RdM            = intf.RdM;
        ExMemM.funct3M        = intf.funct3M;
        ExMemM.PCPlus4M       = intf.PCPlus4M;
        ExMemM.FpLoadM        = intf.FpLoadM;
        ExMemM.FpStoreDataM   = intf.FpStoreDataM;
        ExMemM.RdFM           = intf.RdFM;
        ExMemM.FPUOutM        = intf.FPUOutM;
        ExMemM.FPURegWriteM   = intf.FPURegWriteM;
        ExMemM.MoveOperationM = intf.MoveOperationM;
        intf.ValidW           = MemWbW.ValidW;
        intf.ReadDataW        = MemWbW.ReadDataW;
        intf.RegWriteW        = MemWbW.RegWriteW;
        intf.SelectorW        = MemWbW.SelectorW;
        intf.RdW              = MemWbW.RdW;
        intf.ALUOutW          = MemWbW.ALUOutW;
        intf.PCPlus4W         = MemWbW.PCPlus4W;
        intf.CsrOutW          = MemWbW.CsrOutW;
        intf.RdFW             = MemWbW.RdFW;
        intf.FPUOutW          = MemWbW.FPUOutW;
        intf.MoveOperationW   = MemWbW.MoveOperationW;
        intf.FPURegWriteW     = MemWbW.FPURegWriteW;
    end

    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) axi_intf (clk);

    memory_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
    .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
    .CACHE_WAY(WAY),
    .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
    .CACHE_READ_ONLY(DCACHE_READ_ONLY),
    .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
    .PMA_MAP(PMA_MAP),
    .TLB_COUNT(TLB_ENTRIES),
    .PMP_COUNT(PMP_ENTRIES),
    .PMPADDR_W(PMP_ADDR_W),
    .ASID_W(MMU_ASID_W),
    .VPN_W(MMU_VPN_W),
    .VPN_IDX_W(MMU_IDX_W),
    .PPN_W(MMU_PPN_W),
    .PTE_OFF_W(MMU_PTE_OFF_W)
    ) DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .TrapPendingM(intf.TrapPendingM),
        .DataMode(intf.DataMode),
        .PmpCfg(intf.PmpCfg),
        .PmpAddr(intf.PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .SatpMode(intf.SatpMode),
        .SatpAsid(intf.SatpAsid),
        .SatpPpn(intf.SatpPpn),
        .MStatusSUM(intf.MStatusSUM),
        .MStatusMXR(intf.MStatusMXR),
        .TLBFlush(intf.TLBFlush),
        .TLBFlushAnyVA(intf.TLBFlushAnyVA),
        .TLBFlushAnyAsid(intf.TLBFlushAnyAsid),
        .TLBFlushVPN(intf.TLBFlushVPN),
        .TLBFlushAsid(intf.TLBFlushAsid),
        .ITLBMissF(intf.ITLBMissF),
        .VAddrI(intf.VAddrI),
        .FaultClearI(intf.FaultClearI),
        .PTWBusy(intf.PTWBusy),
        .ITLBWaitF(intf.ITLBWaitF),
        .RefillI(intf.RefillI),
        .RefillVPN(intf.RefillVPN),
        .RefillPPN(intf.RefillPPN),
        .RefillLevel(intf.RefillLevel),
        .RefillFlags(intf.RefillFlags),
        .RefillAsid(intf.RefillAsid),
        .FaultI(intf.FaultI),
        .FaultAccI(intf.FaultAccI),
        .FlushW(intf.FlushW),
        .CPUInvalidateDone(InvalidateDone),
        .CPUInvalidateAll(InvalidateAll),
        .FenceIBusyM(FenceIBusyM),
        .FenceIRestartM(),
        .ExMemM(ExMemM),
        .CsrOutM(intf.CsrOutM),
        .StallW(intf.StallW),
        .MemWbW(MemWbW),
        .MAWAddr(axi_intf.MAWAddr),
        .MAWLen(axi_intf.MAWLen),
        .MAWSize(axi_intf.MAWSize),
        .MAWBurst(axi_intf.MAWBurst),
        .MAWValid(axi_intf.MAWValid),
        .MAWReady(axi_intf.MAWReady),
        .MWData(axi_intf.MWData),
        .MWStrb(axi_intf.MWStrb),
        .MWLast(axi_intf.MWLast),
        .MWValid(axi_intf.MWValid),
        .MWReady(axi_intf.MWReady),
        .MBReady(axi_intf.MBReady),
        .MBResp(axi_intf.MBResp),
        .MBValid(axi_intf.MBValid),
        .MARAddr(axi_intf.MARAddr),
        .MARLen(axi_intf.MARLen),
        .MARSize(axi_intf.MARSize),
        .MARBurst(axi_intf.MARBurst),
        .MARValid(axi_intf.MARValid),
        .MARReady(axi_intf.MARReady),
        .MRReady(axi_intf.MRReady),
        .MRRData(axi_intf.MRRData),
        .MRRResp(axi_intf.MRRResp),
        .MRRLast(axi_intf.MRRLast),
        .MRRValid(axi_intf.MRRValid),
        .CacheHitM(intf.CacheHitM),
        .DataExcM(intf.DataExcM),
        .DataExcCauseM(intf.DataExcCauseM),
        .DataTvalM(intf.DataTvalM)
    );

    axi_resp_t RamRResp, RamBResp;
    axi_resp_t BurstResp;
    logic [63:0] BurstLo, BurstHi, BeatAddr;
    // Latches the read error of the sequence at each read request, because MEM can advance before the last beat, and tracks the beat address.
    always_ff @(posedge clk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            BurstResp <= AXI_OKAY;
            BurstLo   <= '0;
            BurstHi   <= '1;
            BeatAddr  <= '0;
        end
        else if (axi_intf.MARValid && axi_intf.MARReady)
        begin
            BurstResp <= intf.InjResp;
            BurstLo   <= intf.InjLo;
            BurstHi   <= intf.InjHi;
            BeatAddr  <= 64'(axi_intf.MARAddr) & ~64'(FINAL_DATA_WIDTH/8 - 1);
        end
        else if (axi_intf.MRRValid && axi_intf.MRReady)
        begin
            BeatAddr  <= BeatAddr + 64'(FINAL_DATA_WIDTH/8);
        end
    end

    // Replaces the read response of the beats in the error range and the write response with the error the sequence asks for.
    always_comb
    begin
        axi_intf.MRRResp = RamRResp;
        axi_intf.MBResp  = RamBResp;
        if ((BurstResp === AXI_SLVERR || BurstResp === AXI_DECERR) &&
            (BeatAddr <= BurstHi) && (BeatAddr + 64'(FINAL_DATA_WIDTH/8 - 1) >= BurstLo))
        begin
            axi_intf.MRRResp = BurstResp;
        end
        if (intf.InjResp === AXI_SLVERR || intf.InjResp === AXI_DECERR)
        begin
            axi_intf.MBResp  = intf.InjResp;
        end
    end

    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) ram_bus (clk);
    axi_random_stall #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) DataStalls
    (
        .clk(clk),
        .m_MAWAddr(axi_intf.MAWAddr), .s_MAWAddr(ram_bus.MAWAddr),
        .m_MAWLen(axi_intf.MAWLen), .s_MAWLen(ram_bus.MAWLen),
        .m_MAWSize(axi_intf.MAWSize), .s_MAWSize(ram_bus.MAWSize),
        .m_MAWBurst(axi_intf.MAWBurst), .s_MAWBurst(ram_bus.MAWBurst),
        .m_MAWValid(axi_intf.MAWValid), .s_MAWValid(ram_bus.MAWValid),
        .m_MAWReady(axi_intf.MAWReady), .s_MAWReady(ram_bus.MAWReady),
        .m_MWData(axi_intf.MWData), .s_MWData(ram_bus.MWData),
        .m_MWStrb(axi_intf.MWStrb), .s_MWStrb(ram_bus.MWStrb),
        .m_MWLast(axi_intf.MWLast), .s_MWLast(ram_bus.MWLast),
        .m_MWValid(axi_intf.MWValid), .s_MWValid(ram_bus.MWValid),
        .m_MWReady(axi_intf.MWReady), .s_MWReady(ram_bus.MWReady),
        .m_MBReady(axi_intf.MBReady), .s_MBReady(ram_bus.MBReady),
        .m_MBResp(RamBResp), .s_MBResp(ram_bus.MBResp),
        .m_MBValid(axi_intf.MBValid), .s_MBValid(ram_bus.MBValid),
        .m_MARAddr(axi_intf.MARAddr), .s_MARAddr(ram_bus.MARAddr),
        .m_MARLen(axi_intf.MARLen), .s_MARLen(ram_bus.MARLen),
        .m_MARSize(axi_intf.MARSize), .s_MARSize(ram_bus.MARSize),
        .m_MARBurst(axi_intf.MARBurst), .s_MARBurst(ram_bus.MARBurst),
        .m_MARValid(axi_intf.MARValid), .s_MARValid(ram_bus.MARValid),
        .m_MARReady(axi_intf.MARReady), .s_MARReady(ram_bus.MARReady),
        .m_MRReady(axi_intf.MRReady), .s_MRReady(ram_bus.MRReady),
        .m_MRRData(axi_intf.MRRData), .s_MRRData(ram_bus.MRRData),
        .m_MRRResp(RamRResp), .s_MRRResp(ram_bus.MRRResp),
        .m_MRRLast(axi_intf.MRRLast), .s_MRRLast(ram_bus.MRRLast),
        .m_MRRValid(axi_intf.MRRValid), .s_MRRValid(ram_bus.MRRValid)
    );

    risc_data_memory #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) DataMem
    (
        .clk(intf.clk),
        .rst(intf.rst),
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

    bind DUT AXI_Assertions #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) axi_protocol_assertions(
        .clk(clk),
        .rst(rst),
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

    bind cache cache_sva #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .TOTAL_LINES(TOTAL_LINES), .WAY(WAY), .LINE_WORDS(LINE_WORDS)) CacheSva (.*);

    bit ExtraStall;
    // Randomly toggles the extra stall each clock.
    always @(posedge clk)
        ExtraStall <= ($urandom_range(0, 9) == 0);

    logic ReqIh;

    // Returns a random instruction virtual address at a random table level for the mode.
    function automatic logic [FINAL_DATA_WIDTH-1:0] ivaddr (vm_mode_t mode);
        logic [63:0] va;
        int tl;
        va = 64'($urandom);
        tl = $urandom_range(1, vm_levels(mode) - 1);
        va[63:12] = '0;
        va[12 + tl * MMU_IDX_W +: MMU_IDX_W] = MMU_IDX_W'($urandom_range(0, CASES));
        va[12 +: MMU_IDX_W] = MMU_IDX_W'($urandom_range(0, 31));
        return FINAL_DATA_WIDTH'(va);
    endfunction:ivaddr

    // Resets the instruction-side request registers when reset is asserted.
    always_ff @(posedge clk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            ReqIh <= 1'b0;
            intf.VAddrI <= '0;
            intf.FaultClearI <= 1'b0;
        end
        else
        begin
            intf.FaultClearI <= ($urandom_range(0, 3) == 0);
            if (ReqIh && (intf.RefillI || intf.FaultI))
                ReqIh <= 1'b0;
            else if (!ReqIh && !intf.FaultI && (intf.SatpMode != Bare) && ($urandom_range(0, 19) == 0))
            begin
                ReqIh <= 1'b1;
                intf.VAddrI <= ivaddr(intf.SatpMode);
            end
        end
    end

    localparam int DTLB_ENTRIES = TLB_ENTRIES;
    logic [MMU_VPN_W-1:0] LookupVpn;
    logic                 VpnMatch;
    // Drives the DUT translation and status signals onto the interface.
    always_comb
    begin
        intf.DTLBHit     = DUT.DTLBHit;
        intf.DTLBVAFault = DUT.DTLBVAFault;
        intf.IoM         = !DUT.PTWBusy && !DUT.DTLBMissM && !DUT.DataPageM && DUT.DataPmaExists && !DUT.DataPmaCacheable;
        intf.UncachedM   = DUT.UncachedM;
        intf.UcDone      = DUT.UcDone;
        intf.CacheHitC   = DUT.CacheHitC;
        intf.MisPart     = DUT.MisState;
        intf.AxiReq      = {axi_intf.MAWValid, axi_intf.MARValid};
        intf.Busy        = {DUT.UBReady || DUT.URReady, DUT.MisState != MisLo, DUT.FenceState == FENCE_FLUSH, DUT.UcBusy, DUT.AmoWritePhase, DUT.PTWBusy,
                            DUT.DCache.state == AXI_RD_DATA};
        intf.PtePmpFault = DUT.PTWBusy && !DUT.DataPmpAllow && ((DUT.PtwAddr >> FINAL_ADDR_WIDTH) == 0);
        intf.HitLevel    = '0;
        intf.HitClass    = '0;
        LookupVpn        = intf.ALUOutM[MMU_VPN_W+11:12];
        for (int i = DTLB_ENTRIES-1; i >= 0; i--)
        begin
            VpnMatch = DUT.DTLB.Valid[i] && (((DUT.DTLB.VPN[i] ^ LookupVpn) &
                       ~((MMU_VPN_W'(1) << (int'(DUT.DTLB.Level[i]) * MMU_IDX_W)) - MMU_VPN_W'(1))) == '0);
            if (VpnMatch && !DUT.DTLB.Global[i] && (DUT.DTLB.Asid[i] != intf.SatpAsid) && (intf.HitClass == 3'd0))
                intf.HitClass = 3'd4;
        end
        for (int i = DTLB_ENTRIES-1; i >= 0; i--)
        begin
            VpnMatch = DUT.DTLB.Valid[i] && (((DUT.DTLB.VPN[i] ^ LookupVpn) &
                       ~((MMU_VPN_W'(1) << (int'(DUT.DTLB.Level[i]) * MMU_IDX_W)) - MMU_VPN_W'(1))) == '0);
            if (VpnMatch && (DUT.DTLB.Global[i] || (DUT.DTLB.Asid[i] == intf.SatpAsid)))
            begin
                intf.HitLevel = DUT.DTLB.Level[i];
                if (DUT.DTLB.Global[i])
                    intf.HitClass = (DUT.DTLB.Asid[i] == intf.SatpAsid) ? 3'd2 : 3'd1;
                else
                    intf.HitClass = 3'd3;
            end
        end
    end

    // Model the pipeline stall and squash writeback when a pending trap or data fault commits.
    always_comb
    begin
        axi_intf.rst = intf.rst;
        intf.FenceIM = FenceIM;
        intf.ITLBMissF = ReqIh && !intf.FaultI && (intf.SatpMode != Bare);
        intf.StallW  = !intf.CacheHitM || ExtraStall || FenceIBusyM || intf.PTWBusy;
        intf.FlushW  = intf.ValidM && (intf.TrapPendingM || intf.DataExcM) && !intf.StallW;
    end

    int unsigned InvalidateWait;
    // Answers an invalidate request after one to four clocks, as the I-cache stand-in.
    always_ff @(posedge clk or negedge intf.rst)
        if(!intf.rst)
        begin
            InvalidateDone <= 1'b0;
            InvalidateWait <= 0;
        end
        else
        begin
            InvalidateDone <= (InvalidateWait == 1);
            if(InvalidateAll)
                InvalidateWait <= $urandom_range(1, 4);
            else if(InvalidateWait != 0)
                InvalidateWait <= InvalidateWait - 1;
        end

    bind memory_stage memory_sva MemorySva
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

    // Tells the directed sequence the way count of the D-cache.
    initial intf.CacheWays = WAY;

    // Generates the simulation clock.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Selects the test name, falling back to mem_test, and starts the UVM run.
    initial
    begin
        string test_name;
        uvm_cmdline_processor clp;

        test_name = "mem_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "mem_test" && test_name != "mem_berr_test")
                test_name = "mem_test";
        end

        uvm_config_db #(virtual mem_interface)::set(null,"","INTF",intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"","AXI_INTF",axi_intf);
        run_test(test_name);
    end

endmodule

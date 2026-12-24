// Used by sim_fetch.do as the simulation top.
module fetch_top
#(
    parameter string PROGRAM_DIR = "",
    parameter int    WAY         = shared_pkg::CACHE_WAY
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import pipe_pkg::*;
    import fetch_test_pkg::*;

    bit clk;

    fetch_interface intf (clk);

    ifid_t IfIdD;
    // Copies the IF/ID register members onto the interface signals the monitor samples.
    always_comb
    begin
        intf.PCPlus4D       = IfIdD.PCPlus4D;
        intf.InstructionD   = IfIdD.InstructionD;
        intf.ValidD         = IfIdD.ValidD;
        intf.FetchExcD      = IfIdD.FetchExcD;
        intf.FetchExcCauseD = IfIdD.FetchExcCauseD;
        intf.IsCompressedD  = IfIdD.IsCompressedD;
        intf.FetchExcHiD    = IfIdD.FetchExcHiD;
    end

    logic [PMP_ADDR_W:0] PmpNapotMask [PMP_ENTRIES];
    // Derives the PMP NAPOT end masks for each PMP entry from its address.
    always_comb
    begin
        for (int i = 0; i < PMP_ENTRIES; i++)
        begin
            PmpNapotMask[i] = ~({1'b0, intf.PmpAddr[i]} ^ ({1'b0, intf.PmpAddr[i]} + 1'b1));
        end
    end
    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) axi_intf (clk);

    localparam pma_map_t FETCH_MAP = '{MemBase: BENCH_MAP.MemBase, MemLog2: BENCH_MAP.MemLog2,
                                       RomBase: BENCH_MAP.RomBase, RomLog2: BENCH_MAP.RomLog2,
                                       IoBase:  fetch_code_pkg::IO_BASE, IoLimit: fetch_code_pkg::IO_LIMIT};

    axi_resp_t InstrRResp;
    logic BurstErr;
    logic [FINAL_ADDR_WIDTH-1:0] BeatAddr;
    // Latches the error control at each read request, because fetch can advance before the last beat, and tracks the beat address.
    always_ff @(posedge clk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            BurstErr <= 1'b0;
            BeatAddr <= '0;
        end
        else if (axi_intf.MARValid && axi_intf.MARReady)
        begin
            BurstErr <= intf.RespErr;
            BeatAddr <= axi_intf.MARAddr;
        end
        else if (axi_intf.MRRValid && axi_intf.MRReady)
        begin
            BeatAddr <= BeatAddr + FINAL_ADDR_WIDTH'(FINAL_DATA_WIDTH/8);
        end
    end

    // Replaces the ROM read response of the beats in the error range with SLVERR.
    always_comb
    begin
        axi_intf.MRRResp = InstrRResp;
        if (BurstErr && (BeatAddr <= intf.ErrHi) && (BeatAddr + FINAL_ADDR_WIDTH'(FINAL_DATA_WIDTH/8 - 1) >= intf.ErrLo))
        begin
            axi_intf.MRRResp = AXI_SLVERR;
        end
    end

    fetch_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
    .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
    .CACHE_WAY(WAY),
    .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
    .CACHE_READ_ONLY(ICACHE_READ_ONLY),
    .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
    .PMA_MAP(FETCH_MAP),
    .INSTR_W(INSTR_WIDTH),
    .TLB_COUNT(TLB_ENTRIES),
    .PMP_COUNT(PMP_ENTRIES),
    .PMPADDR_W(PMP_ADDR_W),
    .ASID_W(MMU_ASID_W),
    .VPN_W(MMU_VPN_W),
    .VPN_IDX_W(MMU_IDX_W),
    .PPN_W(MMU_PPN_W)
    )  DUT
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .PCF(intf.PCF),
        .PrivMode(intf.PrivMode),
        .PmpCfg(intf.PmpCfg),
        .PmpAddr(intf.PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .SatpMode(intf.SatpMode),
        .SatpAsid(intf.SatpAsid),
        .MStatusSUM(intf.MStatusSUM),
        .MStatusMXR(intf.MStatusMXR),
        .TLBFlush(intf.TLBFlush),
        .TLBFlushAnyVA(intf.TLBFlushAnyVA),
        .TLBFlushAnyAsid(intf.TLBFlushAnyAsid),
        .TLBFlushVPN(intf.TLBFlushVPN),
        .TLBFlushAsid(intf.TLBFlushAsid),
        .RefillI(intf.RefillI),
        .RefillVPN(intf.RefillVPN),
        .RefillPPN(intf.RefillPPN),
        .RefillLevel(intf.RefillLevel),
        .RefillFlags(intf.RefillFlags),
        .RefillAsid(intf.RefillAsid),
        .FaultI(intf.FaultI),
        .FaultAccI(intf.FaultAccI),
        .ITLBMissF(intf.ITLBMissF),
        .FaultClearI(intf.FaultClearI),
        .StallD(intf.StallD),
        .FlushD(intf.FlushD),
        .FenceIM(intf.FenceIM),
        .CPUInvalidateAll(intf.InvalidateAll),
        .CPUInvalidateDone(intf.InvalidateDone),
        .IfIdD(IfIdD),
        .PCPlus4F(intf.PCPlus4F),
        .FetchVAddrF(intf.FetchVAddrF),
        .CacheHitF(intf.CacheHitF),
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
        .MRRValid(axi_intf.MRRValid)
    );

    bit program_dir_set = tb_base_pkg::set_program_dir(PROGRAM_DIR);

    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) wr_intf (clk);

    // Idles the master signals of the second instruction memory until the directed sequence drives them.
    initial
    begin
        wr_intf.MAWValid = 1'b0;
        wr_intf.MWValid  = 1'b0;
        wr_intf.MBReady  = 1'b0;
        wr_intf.MARValid = 1'b0;
        wr_intf.MRReady  = 1'b0;
    end

    risc_instruction_memory #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
                              .AXI_SIZE(CACHE_AXI_SIZE), .INSTR_W(INSTR_WIDTH), .INIT_FILE({PROGRAM_DIR, "/binary1.txt"})) WrMem
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .MAWAddr(wr_intf.MAWAddr),
        .MAWLen(wr_intf.MAWLen),
        .MAWSize(wr_intf.MAWSize),
        .MAWBurst(wr_intf.MAWBurst),
        .MAWValid(wr_intf.MAWValid),
        .MAWReady(wr_intf.MAWReady),
        .MWData(wr_intf.MWData),
        .MWStrb(wr_intf.MWStrb),
        .MWLast(wr_intf.MWLast),
        .MWValid(wr_intf.MWValid),
        .MWReady(wr_intf.MWReady),
        .MBReady(wr_intf.MBReady),
        .MBResp(wr_intf.MBResp),
        .MBValid(wr_intf.MBValid),
        .MARAddr(wr_intf.MARAddr),
        .MARLen(wr_intf.MARLen),
        .MARSize(wr_intf.MARSize),
        .MARBurst(wr_intf.MARBurst),
        .MARValid(wr_intf.MARValid),
        .MARReady(wr_intf.MARReady),
        .MRReady(wr_intf.MRReady),
        .MRRData(wr_intf.MRRData),
        .MRRResp(wr_intf.MRRResp),
        .MRRLast(wr_intf.MRRLast),
        .MRRValid(wr_intf.MRRValid)
    );

    // Tells the directed sequence the way count of the I-cache.
    initial intf.CacheWays = WAY;

    // Stops the run when one I-cache way is larger than a page, which a virtually indexed cache does not allow.
    initial
    begin
        if ((CACHE_TOTAL_LINES / WAY) * fetch_code_pkg::LINE_BYTES > 4096)
            $fatal(1, "I-cache way is larger than 4096 bytes");
        `uvm_info("DIRECTED", "DIRECTED fetch_vipt_geometry", UVM_LOW)
    end

    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) rom_bus (clk);

    axi_random_stall #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) RomStalls
    (
        .clk(clk),
        .m_MAWAddr(axi_intf.MAWAddr), .s_MAWAddr(rom_bus.MAWAddr),
        .m_MAWLen(axi_intf.MAWLen), .s_MAWLen(rom_bus.MAWLen),
        .m_MAWSize(axi_intf.MAWSize), .s_MAWSize(rom_bus.MAWSize),
        .m_MAWBurst(axi_intf.MAWBurst), .s_MAWBurst(rom_bus.MAWBurst),
        .m_MAWValid(axi_intf.MAWValid), .s_MAWValid(rom_bus.MAWValid),
        .m_MAWReady(axi_intf.MAWReady), .s_MAWReady(rom_bus.MAWReady),
        .m_MWData(axi_intf.MWData), .s_MWData(rom_bus.MWData),
        .m_MWStrb(axi_intf.MWStrb), .s_MWStrb(rom_bus.MWStrb),
        .m_MWLast(axi_intf.MWLast), .s_MWLast(rom_bus.MWLast),
        .m_MWValid(axi_intf.MWValid), .s_MWValid(rom_bus.MWValid),
        .m_MWReady(axi_intf.MWReady), .s_MWReady(rom_bus.MWReady),
        .m_MBReady(axi_intf.MBReady), .s_MBReady(rom_bus.MBReady),
        .m_MBResp(axi_intf.MBResp), .s_MBResp(rom_bus.MBResp),
        .m_MBValid(axi_intf.MBValid), .s_MBValid(rom_bus.MBValid),
        .m_MARAddr(axi_intf.MARAddr), .s_MARAddr(rom_bus.MARAddr),
        .m_MARLen(axi_intf.MARLen), .s_MARLen(rom_bus.MARLen),
        .m_MARSize(axi_intf.MARSize), .s_MARSize(rom_bus.MARSize),
        .m_MARBurst(axi_intf.MARBurst), .s_MARBurst(rom_bus.MARBurst),
        .m_MARValid(axi_intf.MARValid), .s_MARValid(rom_bus.MARValid),
        .m_MARReady(axi_intf.MARReady), .s_MARReady(rom_bus.MARReady),
        .m_MRReady(axi_intf.MRReady), .s_MRReady(rom_bus.MRReady),
        .m_MRRData(axi_intf.MRRData), .s_MRRData(rom_bus.MRRData),
        .m_MRRResp(InstrRResp), .s_MRRResp(rom_bus.MRRResp),
        .m_MRRLast(axi_intf.MRRLast), .s_MRRLast(rom_bus.MRRLast),
        .m_MRRValid(axi_intf.MRRValid), .s_MRRValid(rom_bus.MRRValid)
    );

    risc_instruction_memory #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
                              .AXI_SIZE(CACHE_AXI_SIZE), .INSTR_W(INSTR_WIDTH), .INIT_FILE({PROGRAM_DIR, "/binary1.txt"})) InstrMem
    (
        .clk(intf.clk),
        .rst(intf.rst),
        .MAWAddr(rom_bus.MAWAddr),
        .MAWLen(rom_bus.MAWLen),
        .MAWSize(rom_bus.MAWSize),
        .MAWBurst(rom_bus.MAWBurst),
        .MAWValid(rom_bus.MAWValid),
        .MAWReady(rom_bus.MAWReady),
        .MWData(rom_bus.MWData),
        .MWStrb(rom_bus.MWStrb),
        .MWLast(rom_bus.MWLast),
        .MWValid(rom_bus.MWValid),
        .MWReady(rom_bus.MWReady),
        .MBReady(rom_bus.MBReady),
        .MBResp(rom_bus.MBResp),
        .MBValid(rom_bus.MBValid),
        .MARAddr(rom_bus.MARAddr),
        .MARLen(rom_bus.MARLen),
        .MARSize(rom_bus.MARSize),
        .MARBurst(rom_bus.MARBurst),
        .MARValid(rom_bus.MARValid),
        .MARReady(rom_bus.MARReady),
        .MRReady(rom_bus.MRReady),
        .MRRData(rom_bus.MRRData),
        .MRRResp(rom_bus.MRRResp),
        .MRRLast(rom_bus.MRRLast),
        .MRRValid(rom_bus.MRRValid)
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

    // Code placement (fetch_code_pkg): straddling instructions at page and line boundaries.
    initial
    begin
        #1;
        foreach (InstrMem.mem[i])
        begin
            for (int k = 0; k < FINAL_DATA_WIDTH/INSTR_WIDTH; k++)
            begin
                InstrMem.mem[i][INSTR_WIDTH*k +: INSTR_WIDTH] = fetch_code_pkg::overlay((FINAL_DATA_WIDTH/INSTR_WIDTH)*i + k, InstrMem.mem[i][INSTR_WIDTH*k +: INSTR_WIDTH]);
            end
        end
    end

    bind fetch_stage fetch_sva FetchSva (.*);

    // Derives the fetch stall and flush controls and the TLB flush signals from the cache and ITLB state.
    always_comb
    begin
        axi_intf.rst = intf.rst;
        rom_bus.rst = intf.rst;
        intf.StallD = intf.StallBit | (!intf.CacheHitF) | intf.ITLBMissF;
        intf.FlushD = intf.FlushBit & ((!intf.StallD) | intf.FlushUnderStall);
        intf.TLBFlush = intf.TLBFlushBit & intf.CacheHitF;
        intf.TLBFlushAnyVA = intf.TLBFlushAnyVABit;
        intf.TLBFlushAnyAsid = intf.TLBFlushAnyAsidBit;
        intf.TLBFlushVPN = intf.TLBFlushVPNBit;
        intf.TLBFlushAsid = intf.TLBFlushAsidBit;
    end

    localparam int ITLB_ENTRIES = 8;
    logic [MMU_VPN_W-1:0] LookupVpn;
    logic                 VpnMatch;
    // Derives the ITLB hit level and class for the current fetch address from the ITLB contents.
    always_comb
    begin
        intf.CacheHitRawF = DUT.CacheHitRawF;
        intf.ParcelF     = DUT.ParcelF;
        intf.ITLBHit     = DUT.ITLBHit;
        intf.ITLBVAFault = DUT.ITLBVAFault;
        intf.HitLevel    = '0;
        intf.HitClass    = '0;
        LookupVpn        = intf.PCF[MMU_VPN_W+11:12];
        for (int i = ITLB_ENTRIES-1; i >= 0; i--)
        begin
            VpnMatch = DUT.ITLB.Valid[i] && (((DUT.ITLB.VPN[i] ^ LookupVpn) &
                       ~((MMU_VPN_W'(1) << (int'(DUT.ITLB.Level[i]) * MMU_IDX_W)) - MMU_VPN_W'(1))) == '0);
            if (VpnMatch && !DUT.ITLB.Global[i] && (DUT.ITLB.Asid[i] != intf.SatpAsid) && (intf.HitClass == 3'd0))
                intf.HitClass = 3'd4;
        end
        for (int i = ITLB_ENTRIES-1; i >= 0; i--)
        begin
            VpnMatch = DUT.ITLB.Valid[i] && (((DUT.ITLB.VPN[i] ^ LookupVpn) &
                       ~((MMU_VPN_W'(1) << (int'(DUT.ITLB.Level[i]) * MMU_IDX_W)) - MMU_VPN_W'(1))) == '0);
            if (VpnMatch && (DUT.ITLB.Global[i] || (DUT.ITLB.Asid[i] == intf.SatpAsid)))
            begin
                intf.HitLevel = DUT.ITLB.Level[i];
                if (DUT.ITLB.Global[i])
                    intf.HitClass = (DUT.ITLB.Asid[i] == intf.SatpAsid) ? 3'd2 : 3'd1;
                else
                    intf.HitClass = 3'd3;
            end
        end
    end

    int unsigned WalkWait;
    int unsigned WalkLevel;
    // Draws a random page-walk level on every clock.
    always @(posedge clk)
        WalkLevel <= $urandom_range(0, 1) ? 0 : $urandom_range(0, vm_levels(intf.SatpMode) - 1);
    // Returns random refills or faults to the ITLB after a random walk wait.
    always_ff @(posedge clk or negedge intf.rst)
    begin
        if (!intf.rst)
        begin
            WalkWait <= 0;
            intf.RefillI <= 1'b0;
            intf.RefillVPN <= '0;
            intf.RefillPPN <= '0;
            intf.RefillLevel <= '0;
            intf.RefillFlags <= '0;
            intf.RefillAsid <= '0;
            intf.FaultI <= 1'b0;
            intf.FaultAccI <= 1'b0;
        end
        else
        begin
            intf.RefillI <= 1'b0;
            if (intf.FaultClearI)
            begin
                intf.FaultI <= 1'b0;
                intf.FaultAccI <= 1'b0;
            end
            if (intf.ITLBMissF && !intf.RefillI)
            begin
                if (WalkWait == 0)
                    WalkWait <= $urandom_range(1, 4);
                else if (WalkWait > 1)
                    WalkWait <= WalkWait - 1;
                else if (intf.WalkForce || $urandom_range(0, 9) < 8)
                begin
                    WalkWait <= 0;
                    intf.RefillI <= 1'b1;
                    intf.RefillVPN <= intf.PCF[MMU_VPN_W+11:12];
                    intf.RefillLevel <= 3'(WalkLevel);
                    intf.RefillAsid <= intf.SatpAsid;
                    intf.RefillPPN <= MMU_PPN_W'($urandom_range(0, 33));
                    if (WalkLevel != 0)
                    begin
                        intf.RefillPPN <= '0;
                        if ($urandom_range(0, 1))
                            intf.RefillPPN[WalkLevel * MMU_IDX_W] <= 1'b1;
                    end
                    if ($urandom_range(0, 1))
                        intf.RefillFlags <= {1'($urandom_range(0, 3) == 0), (6'($urandom) & 6'b110111) | 6'b010100 | ((intf.PrivMode == UserMode) ? 6'b001000 : 6'b0)};
                    else
                        intf.RefillFlags <= 7'($urandom);
                    if (intf.WalkForce)
                    begin
                        intf.RefillLevel <= '0;
                        intf.RefillPPN <= intf.WalkPPN;
                        intf.RefillFlags <= intf.WalkFlags;
                    end
                end
                else
                begin
                    WalkWait <= 0;
                    intf.FaultI <= 1'b1;
                    intf.FaultAccI <= $urandom_range(0, 1);
                end
            end
        end
    end

    // Generates the clock by toggling clk every half CLK_PERIOD.
    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    // Publishes the interfaces to the UVM config database and starts fetch_test.
    initial
    begin
        uvm_config_db #(virtual fetch_interface)::set(null,"","INTF",intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"uvm_test_top.env.predictor","I_AXI",axi_intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"","W_AXI",wr_intf);
        run_test("fetch_test");
    end

endmodule

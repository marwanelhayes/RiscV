// =============================================================================
// fetch_top.sv
// -----------------------------------------------------------------------------
// Fetch stage top-level testbench module for UVM verification.
// =============================================================================
module fetch_top
#(
    parameter string PROGRAM_DIR = ""   // program image directory: vsim -gPROGRAM_DIR=<dir>
);

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uvm_pkg::uvm_cmdline_processor;
    import shared_pkg::*;
    import fetch_test_pkg::*;

    bit clk;

    fetch_interface intf (clk);
    axi_interface #(FINAL_DATA_WIDTH,FINAL_ADDR_WIDTH,CACHE_AXI_SIZE) axi_intf (clk);


    fetch_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
    .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
    .CACHE_WAY(CACHE_WAY),
    .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
    .CACHE_READ_ONLY(ICACHE_READ_ONLY),
    .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
    .PMA_MAP(BENCH_MAP),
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
        .StallD(intf.StallD), // Stall on cache miss
        .FlushD(intf.FlushD), // Flush on control hazard
        .FenceIM(intf.FenceIM),
        .CPUInvalidateAll(1'b0),
        .CPUInvalidateDone(),
        .PCPlus4D(intf.PCPlus4D),
        .InstructionD(intf.InstructionD),
        .ValidD(intf.ValidD),
        .FetchExcD(intf.FetchExcD),
        .FetchExcCauseD(intf.FetchExcCauseD),
        .PCPlus4F(intf.PCPlus4F),
        .IsCompressedD(intf.IsCompressedD),
        .FetchExcHiD(intf.FetchExcHiD),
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

    // Published to the TB before any initial block runs (variable initializer)
    bit program_dir_set = tb_base_pkg::set_program_dir(PROGRAM_DIR);

    risc_instruction_memory #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
                              .AXI_SIZE(CACHE_AXI_SIZE), .INSTR_W(INSTR_WIDTH), .INIT_FILE({PROGRAM_DIR, "/binary1.txt"})) InstrMem
    (
        .clk(intf.clk),
        .rst(intf.rst),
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
    // The ROM is patched after its image load; the predictor follows the refills (I_AXI) and
    // the memory checker applies the same overlay to the expected image.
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

    // Timing assertions (Verification/Core/<unit>/<unit>_sva.sv)
    bind fetch_stage fetch_sva FetchSva (.*);

    always_comb
    begin
        axi_intf.rst = intf.rst;
        // Stall on cache miss, ITLB miss (walk or ITLBWaitF in the core) or if the sequence item explicitly requests a stall
        intf.StallD = intf.StallBit | (!intf.CacheHitF) | intf.ITLBMissF;
        intf.FlushD = intf.FlushBit & (!intf.StallD); // Flush on control hazard
        // A flush commits in M, which a cache miss freezes (MemStall): never during a miss
        intf.TLBFlush = intf.TLBFlushBit & intf.CacheHitF;
        intf.TLBFlushAnyVA = intf.TLBFlushAnyVABit;
        intf.TLBFlushAnyAsid = intf.TLBFlushAnyAsidBit;
        intf.TLBFlushVPN = intf.TLBFlushVPNBit;
        intf.TLBFlushAsid = intf.TLBFlushAsidBit;
    end

    // Coverage-only view of the ITLB (never compared): the lowest entry that hits, else the
    // lowest entry whose VPN matches under another ASID. Mask rule restated from Priv §12.3.2 step 10.
    localparam int ITLB_ENTRIES = 8;        // matches the ITLB's ENTRIES
    logic [MMU_VPN_W-1:0] LookupVpn;
    logic                 VpnMatch;
    always_comb
    begin
        intf.FenceIM     = 1'b0;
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

    // Walker stand-in (memory_stage PTW): answers the current ITLB miss after
    // 1-4 cycles with a one-cycle refill for PCF's page, or with a walk fault
    // held until FaultClearI (ptw.sv: a new fault wins over the clear)
    int unsigned WalkWait;
    int unsigned WalkLevel;     // page level of the next refill: half 4 KiB, the rest a superpage of the mode
    always @(posedge clk)
        WalkLevel <= $urandom_range(0, 1) ? 0 : $urandom_range(0, vm_levels(intf.SatpMode) - 1);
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
                else if ($urandom_range(0, 9) < 8)
                begin
                    WalkWait <= 0;
                    intf.RefillI <= 1'b1;
                    intf.RefillVPN <= intf.PCF[MMU_VPN_W+11:12];
                    intf.RefillLevel <= 3'(WalkLevel);
                    intf.RefillAsid <= intf.SatpAsid;
                    // PPN: RAM pages 0-33; superpage: PA = VA low bits, or one superpage above
                    intf.RefillPPN <= MMU_PPN_W'($urandom_range(0, 33));
                    if (WalkLevel != 0)
                    begin
                        intf.RefillPPN <= '0;
                        if ($urandom_range(0, 1))
                            intf.RefillPPN[WalkLevel * MMU_IDX_W] <= 1'b1;
                    end
                    // Half of the leaves are executable with A set and U matching the mode; a quarter are global
                    if ($urandom_range(0, 1))
                        intf.RefillFlags <= {1'($urandom_range(0, 3) == 0), (6'($urandom) & 6'b110111) | 6'b010100 | ((intf.PrivMode == UserMode) ? 6'b001000 : 6'b0)};
                    else
                        intf.RefillFlags <= 7'($urandom);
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

    initial
    begin
        clk = 0;
        forever
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    initial
    begin
        string test_name;
        uvm_cmdline_processor clp;

        test_name = "fetch_test";
        clp = uvm_cmdline_processor::get_inst();
        if (clp.get_arg_value("+UVM_TESTNAME=", test_name))
        begin
            if (test_name != "fetch_test")
                test_name = "fetch_test";
        end

        uvm_config_db #(virtual fetch_interface)::set(null,"","INTF",intf);
        uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
            CACHE_AXI_SIZE))::set(null,"uvm_test_top.env.predictor","I_AXI",axi_intf);
        run_test(test_name);
    end

endmodule

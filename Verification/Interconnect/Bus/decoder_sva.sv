import uvm_pkg::*;

// Used by bus_top via bind axi_decoder.
module decoder_sva
#(
    parameter int          ADDR_WIDTH = 32,
    parameter logic [63:0] CLINT_BASE = 64'h0200_0000,
    parameter int          CLINT_LOG2 = 16,
    parameter logic [63:0] IO_BASE    = 64'h0010_0000,
    parameter logic [63:0] IO_LIMIT   = 64'h1000_1000,
    parameter logic [63:0] ROM_BASE   = 64'h0000_1000,
    parameter int          ROM_LOG2   = 12,
    parameter logic [63:0] DRAM_BASE  = 64'h8000_0000,
    parameter int          DRAM_LOG2  = 26
)
(
    input logic                  clk,
    input logic                  rst,
    input logic [2:0]            kDram,
    input logic [2:0]            kRom,
    input logic [2:0]            kApb,
    input logic [2:0]            kClint,
    input logic [2:0]            RdTgt,
    input logic [2:0]            WrTgt,
    input logic                  RdBusy,
    input logic                  WrBusy,

    input logic [ADDR_WIDTH-1:0] DramARAddr,
    input logic                  DramARValid,
    input logic                  DramARReady,
    input logic [ADDR_WIDTH-1:0] DramAWAddr,
    input logic                  DramAWValid,
    input logic                  DramAWReady,
    input logic                  DramRReady,
    input logic                  DramRValid,
    input logic                  DramBReady,
    input logic                  DramBValid,
    input logic [ADDR_WIDTH-1:0] RomARAddr,
    input logic                  RomARValid,
    input logic                  RomARReady,
    input logic [ADDR_WIDTH-1:0] RomAWAddr,
    input logic                  RomAWValid,
    input logic                  RomAWReady,
    input logic                  RomRReady,
    input logic                  RomRValid,
    input logic                  RomBReady,
    input logic                  RomBValid,
    input logic [ADDR_WIDTH-1:0] ApbARAddr,
    input logic                  ApbARValid,
    input logic                  ApbARReady,
    input logic [ADDR_WIDTH-1:0] ApbAWAddr,
    input logic                  ApbAWValid,
    input logic                  ApbAWReady,
    input logic                  ApbRReady,
    input logic                  ApbRValid,
    input logic                  ApbBReady,
    input logic                  ApbBValid,
    input logic [ADDR_WIDTH-1:0] ClintARAddr,
    input logic                  ClintARValid,
    input logic                  ClintARReady,
    input logic [ADDR_WIDTH-1:0] ClintAWAddr,
    input logic                  ClintAWValid,
    input logic                  ClintAWReady,
    input logic                  ClintRReady,
    input logic                  ClintRValid,
    input logic                  ClintBReady,
    input logic                  ClintBValid,
    input logic                  DramWValid,
    input logic                  RomWValid,
    input logic                  ApbWValid,
    input logic                  ClintWValid,
    input logic                  MRRValid,
    input logic                  MBValid,
    input logic                  MWValid,
    input logic                  DramWReady,
    input logic                  RomWReady,
    input logic                  ApbWReady,
    input logic                  ClintWReady,
    input logic                  DramWLast,
    input logic                  RomWLast,
    input logic                  ApbWLast,
    input logic                  ClintWLast
);

    logic [3:0]      TgtWValid, TgtWLastHs, TgtBHs, TgtAWValid, TgtWClosed;
    logic [3:0][2:0] TgtId;

    // Collects the write channel strobes of the four targets.
    always_comb
    begin
        TgtId      = {kClint, kApb, kRom, kDram};
        TgtWValid  = {ClintWValid, ApbWValid, RomWValid, DramWValid};
        TgtWLastHs = TgtWValid & {ClintWReady, ApbWReady, RomWReady, DramWReady} & {ClintWLast, ApbWLast, RomWLast, DramWLast};
        TgtBHs     = {ClintBValid, ApbBValid, RomBValid, DramBValid} & {ClintBReady, ApbBReady, RomBReady, DramBReady};
        TgtAWValid = {ClintAWValid, ApbAWValid, RomAWValid, DramAWValid};
    end

    for (genvar t = 0; t < 4; t++) begin : g_wclosed
        // Holds that the target took the last write beat of a write that has no response yet.
        always_ff @(posedge clk or negedge rst)
        begin
            if (!rst)
                TgtWClosed[t] <= 1'b0;
            else if (TgtWLastHs[t])
                TgtWClosed[t] <= 1'b1;
            else if (TgtBHs[t])
                TgtWClosed[t] <= 1'b0;
        end

        // Checks that a target sees write data only for its own write address or its own write in flight, up to the last beat.
        a_w_owner: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    TgtWValid[t] |-> !TgtWClosed[t] && (TgtAWValid[t] || (WrBusy && WrTgt == TgtId[t])))
            else uvm_report_error("SVA_DEC", "WVALID at a target after its last write beat or without its write address");
        // Covers write data offered by the manager while the target still owes its response.
        a_w_owner_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) TgtWClosed[t] && MWValid);
    end

    // Checks that no VALID leaves the decoder during reset.
    a_reset_quiet: assert property (@(posedge clk) rst === 1'b0 |->
                                    !(MRRValid || MBValid || DramARValid || DramAWValid || DramWValid || RomARValid || RomAWValid || RomWValid ||
                                      ApbARValid || ApbAWValid || ApbWValid || ClintARValid || ClintAWValid || ClintWValid))
        else uvm_report_error("SVA_DEC", "VALID high during reset");
    // Covers the a_reset_quiet property.
    a_reset_quiet_cover: cover property (@(posedge clk) rst === 1'b0 |->
                                    !(MRRValid || MBValid || DramARValid || DramAWValid || DramWValid || RomARValid || RomAWValid || RomWValid ||
                                      ApbARValid || ApbAWValid || ApbWValid || ClintARValid || ClintAWValid || ClintWValid));

    // Returns whether an address lies in the CLINT window.
    function automatic bit in_clint (input logic [ADDR_WIDTH-1:0] a);
        return (a >> CLINT_LOG2) == (ADDR_WIDTH'(CLINT_BASE) >> CLINT_LOG2);
    endfunction:in_clint

    // Returns whether an address lies in the APB I/O window outside the CLINT window.
    function automatic bit in_apb (input logic [ADDR_WIDTH-1:0] a);
        return (a >= ADDR_WIDTH'(IO_BASE)) && (a < ADDR_WIDTH'(IO_LIMIT)) && !in_clint(a);
    endfunction:in_apb

    // Returns whether an address lies in the boot ROM window.
    function automatic bit in_rom (input logic [ADDR_WIDTH-1:0] a);
        return (a >> ROM_LOG2) == (ADDR_WIDTH'(ROM_BASE) >> ROM_LOG2);
    endfunction:in_rom

    // Returns whether an address lies in the DRAM window.
    function automatic bit in_dram (input logic [ADDR_WIDTH-1:0] a);
        return (a >> DRAM_LOG2) == (ADDR_WIDTH'(DRAM_BASE) >> DRAM_LOG2);
    endfunction:in_dram

    // Checks that ARVALID of DRAM only occurs for an address inside the DRAM window.
    a_dram_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramARValid |-> in_dram(DramARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of DRAM for an address outside the DRAM window");
    // Covers an accepted AR handshake to DRAM.
    a_dram_ar_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramARValid && DramARReady);

    // Checks that AWVALID of DRAM only occurs for an address inside the DRAM window.
    a_dram_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramAWValid |-> in_dram(DramAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of DRAM for an address outside the DRAM window");
    // Covers an accepted AW handshake to DRAM.
    a_dram_aw_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramAWValid && DramAWReady);

    // Checks that RREADY of DRAM only occurs while DRAM is the target of the read in flight.
    a_dram_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramRReady |-> RdBusy && RdTgt == kDram)
        else uvm_report_error("SVA_DEC", "RREADY of DRAM while DRAM is not the target of the read in flight");
    // Covers an accepted R beat from DRAM.
    a_dram_r_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramRReady && DramRValid);

    // Checks that BREADY of DRAM only occurs while DRAM is the target of the write in flight.
    a_dram_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramBReady |-> WrBusy && WrTgt == kDram)
        else uvm_report_error("SVA_DEC", "BREADY of DRAM while DRAM is not the target of the write in flight");
    // Covers an accepted B response from DRAM.
    a_dram_b_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramBReady && DramBValid);

    // Checks that ARVALID of ROM only occurs for an address inside the ROM window.
    a_rom_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomARValid |-> in_rom(RomARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of ROM for an address outside the ROM window");
    // Covers an accepted AR handshake to ROM.
    a_rom_ar_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomARValid && RomARReady);

    // Checks that AWVALID of ROM only occurs for an address inside the ROM window.
    a_rom_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomAWValid |-> in_rom(RomAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of ROM for an address outside the ROM window");
    // Covers an accepted AW handshake to ROM.
    a_rom_aw_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomAWValid && RomAWReady);

    // Checks that RREADY of ROM only occurs while ROM is the target of the read in flight.
    a_rom_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomRReady |-> RdBusy && RdTgt == kRom)
        else uvm_report_error("SVA_DEC", "RREADY of ROM while ROM is not the target of the read in flight");
    // Covers an accepted R beat from ROM.
    a_rom_r_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomRReady && RomRValid);

    // Checks that BREADY of ROM only occurs while ROM is the target of the write in flight.
    a_rom_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomBReady |-> WrBusy && WrTgt == kRom)
        else uvm_report_error("SVA_DEC", "BREADY of ROM while ROM is not the target of the write in flight");
    // Covers an accepted B response from ROM.
    a_rom_b_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomBReady && RomBValid);

    // Checks that ARVALID of APB only occurs for an address inside the APB window.
    a_apb_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbARValid |-> in_apb(ApbARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of APB for an address outside the APB window");
    // Covers an accepted AR handshake to APB.
    a_apb_ar_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbARValid && ApbARReady);

    // Checks that AWVALID of APB only occurs for an address inside the APB window.
    a_apb_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbAWValid |-> in_apb(ApbAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of APB for an address outside the APB window");
    // Covers an accepted AW handshake to APB.
    a_apb_aw_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbAWValid && ApbAWReady);

    // Checks that RREADY of APB only occurs while APB is the target of the read in flight.
    a_apb_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbRReady |-> RdBusy && RdTgt == kApb)
        else uvm_report_error("SVA_DEC", "RREADY of APB while APB is not the target of the read in flight");
    // Covers an accepted R beat from APB.
    a_apb_r_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbRReady && ApbRValid);

    // Checks that BREADY of APB only occurs while APB is the target of the write in flight.
    a_apb_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbBReady |-> WrBusy && WrTgt == kApb)
        else uvm_report_error("SVA_DEC", "BREADY of APB while APB is not the target of the write in flight");
    // Covers an accepted B response from APB.
    a_apb_b_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbBReady && ApbBValid);

    // Checks that ARVALID of CLINT only occurs for an address inside the CLINT window.
    a_clint_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintARValid |-> in_clint(ClintARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of CLINT for an address outside the CLINT window");
    // Covers an accepted AR handshake to CLINT.
    a_clint_ar_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintARValid && ClintARReady);

    // Checks that AWVALID of CLINT only occurs for an address inside the CLINT window.
    a_clint_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintAWValid |-> in_clint(ClintAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of CLINT for an address outside the CLINT window");
    // Covers an accepted AW handshake to CLINT.
    a_clint_aw_window_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintAWValid && ClintAWReady);

    // Checks that RREADY of CLINT only occurs while CLINT is the target of the read in flight.
    a_clint_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintRReady |-> RdBusy && RdTgt == kClint)
        else uvm_report_error("SVA_DEC", "RREADY of CLINT while CLINT is not the target of the read in flight");
    // Covers an accepted R beat from CLINT.
    a_clint_r_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintRReady && ClintRValid);

    // Checks that BREADY of CLINT only occurs while CLINT is the target of the write in flight.
    a_clint_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintBReady |-> WrBusy && WrTgt == kClint)
        else uvm_report_error("SVA_DEC", "BREADY of CLINT while CLINT is not the target of the write in flight");
    // Covers an accepted B response from CLINT.
    a_clint_b_target_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintBReady && ClintBValid);

    // Checks that ARVALID is asserted at no more than one target.
    a_onehot_arvalid: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramARValid, RomARValid, ApbARValid, ClintARValid}))
        else uvm_report_error("SVA_DEC", "ARVALID at more than one target");
    // Covers ARVALID asserted at exactly one target.
    a_onehot_arvalid_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot({DramARValid, RomARValid, ApbARValid, ClintARValid}));

    // Checks that AWVALID is asserted at no more than one target.
    a_onehot_awvalid: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramAWValid, RomAWValid, ApbAWValid, ClintAWValid}))
        else uvm_report_error("SVA_DEC", "AWVALID at more than one target");
    // Covers AWVALID asserted at exactly one target.
    a_onehot_awvalid_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot({DramAWValid, RomAWValid, ApbAWValid, ClintAWValid}));

    // Checks that RREADY is asserted at no more than one target.
    a_onehot_rready: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramRReady, RomRReady, ApbRReady, ClintRReady}))
        else uvm_report_error("SVA_DEC", "RREADY at more than one target");
    // Covers RREADY asserted at exactly one target.
    a_onehot_rready_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot({DramRReady, RomRReady, ApbRReady, ClintRReady}));

    // Checks that BREADY is asserted at no more than one target.
    a_onehot_bready: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramBReady, RomBReady, ApbBReady, ClintBReady}))
        else uvm_report_error("SVA_DEC", "BREADY at more than one target");
    // Covers BREADY asserted at exactly one target.
    a_onehot_bready_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot({DramBReady, RomBReady, ApbBReady, ClintBReady}));

endmodule

// Used by bus_top as Window32M and Window128M.
module decoder_window_probe
    import shared_pkg::*;
#(
    parameter int DRAM_LOG2 = 26
)
(
    input logic clk
);

    logic                        rst = 1'b0;
    logic [SOC_ADDR_WIDTH-1:0]   MARAddr = '0;
    logic [SOC_ADDR_WIDTH-1:0]   MAWAddr = '0;
    logic                        MARValid = 1'b0;
    logic                        MAWValid = 1'b0;
    logic                        MWValid = 1'b0;
    logic                        MARReady, MAWReady, MWReady, MRRValid, MBValid, DramARValid, DramAWValid;
    axi_resp_t                   MRRResp, MBResp;

    axi_decoder #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .CLINT_BASE(64'(SOC_CLINT_BASE)), .CLINT_LOG2(SOC_CLINT_LOG2), .IO_BASE(SOC_IO_BASE), .IO_LIMIT(SOC_IO_LIMIT), .ROM_BASE(SOC_ROM_BASE), .ROM_LOG2(SOC_ROM_LOG2),
        .DRAM_BASE(SOC_DRAM_BASE), .DRAM_LOG2(DRAM_LOG2)) Dec
    (
        .clk(clk), .rst(rst),
        .MAWAddr(MAWAddr), .MAWLen(8'd0), .MAWSize(CACHE_AXI_SIZE'(0)), .MAWBurst(INCR), .MAWValid(MAWValid), .MAWReady(MAWReady),
        .MWData('0), .MWStrb('1), .MWLast(1'b1), .MWValid(MWValid), .MWReady(MWReady),
        .MBReady(1'b1), .MBResp(MBResp), .MBValid(MBValid),
        .MARAddr(MARAddr), .MARLen(8'd0), .MARSize(CACHE_AXI_SIZE'(0)), .MARBurst(INCR), .MARValid(MARValid), .MARReady(MARReady),
        .MRReady(1'b1), .MRRData(), .MRRResp(MRRResp), .MRRLast(), .MRRValid(MRRValid),
        .DramAWAddr(), .DramAWLen(), .DramAWSize(), .DramAWBurst(), .DramAWValid(DramAWValid), .DramAWReady(1'b1),
        .DramWData(), .DramWStrb(), .DramWLast(), .DramWValid(), .DramWReady(1'b1),
        .DramBReady(), .DramBResp(AXI_OKAY), .DramBValid(1'b0),
        .DramARAddr(), .DramARLen(), .DramARSize(), .DramARBurst(), .DramARValid(DramARValid), .DramARReady(1'b1),
        .DramRReady(), .DramRData('0), .DramRResp(AXI_OKAY), .DramRLast(1'b0), .DramRValid(1'b0),
        .RomAWAddr(), .RomAWLen(), .RomAWSize(), .RomAWBurst(), .RomAWValid(), .RomAWReady(1'b1),
        .RomWData(), .RomWStrb(), .RomWLast(), .RomWValid(), .RomWReady(1'b1),
        .RomBReady(), .RomBResp(AXI_OKAY), .RomBValid(1'b0),
        .RomARAddr(), .RomARLen(), .RomARSize(), .RomARBurst(), .RomARValid(), .RomARReady(1'b1),
        .RomRReady(), .RomRData('0), .RomRResp(AXI_OKAY), .RomRLast(1'b0), .RomRValid(1'b0),
        .ApbAWAddr(), .ApbAWLen(), .ApbAWSize(), .ApbAWBurst(), .ApbAWValid(), .ApbAWReady(1'b1),
        .ApbWData(), .ApbWStrb(), .ApbWLast(), .ApbWValid(), .ApbWReady(1'b1),
        .ApbBReady(), .ApbBResp(AXI_OKAY), .ApbBValid(1'b0),
        .ApbARAddr(), .ApbARLen(), .ApbARSize(), .ApbARBurst(), .ApbARValid(), .ApbARReady(1'b1),
        .ApbRReady(), .ApbRData('0), .ApbRResp(AXI_OKAY), .ApbRLast(1'b0), .ApbRValid(1'b0),
        .ClintAWAddr(), .ClintAWLen(), .ClintAWSize(), .ClintAWBurst(), .ClintAWValid(), .ClintAWReady(1'b1),
        .ClintWData(), .ClintWStrb(), .ClintWLast(), .ClintWValid(), .ClintWReady(1'b1),
        .ClintBReady(), .ClintBResp(AXI_OKAY), .ClintBValid(1'b0),
        .ClintARAddr(), .ClintARLen(), .ClintARSize(), .ClintARBurst(), .ClintARValid(), .ClintARReady(1'b1),
        .ClintRReady(), .ClintRData('0), .ClintRResp(AXI_OKAY), .ClintRLast(1'b0), .ClintRValid(1'b0)
    );

    // Returns whether an address lies in the DRAM window of this size.
    function automatic bit in_window (input logic [SOC_ADDR_WIDTH-1:0] a);
        return (a >= SOC_ADDR_WIDTH'(SOC_DRAM_BASE)) &&
               ((a - SOC_ADDR_WIDTH'(SOC_DRAM_BASE)) < (SOC_ADDR_WIDTH'(1) << DRAM_LOG2));
    endfunction:in_window

    // Checks that a read reaches DRAM exactly when its address lies in the window.
    a_window_ar: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) MARValid |-> DramARValid == in_window(MARAddr))
        else uvm_report_error("SVA_WIN", "DRAM read routing differs from the window");
    // Covers the a_window_ar property.
    a_window_ar_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) MARValid |-> DramARValid == in_window(MARAddr));

    // Checks that a write reaches DRAM exactly when its address lies in the window.
    a_window_aw: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) MAWValid |-> DramAWValid == in_window(MAWAddr))
        else uvm_report_error("SVA_WIN", "DRAM write routing differs from the window");
    // Covers the a_window_aw property.
    a_window_aw_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) MAWValid |-> DramAWValid == in_window(MAWAddr));

    // Checks that a read next to the window answers DECERR.
    a_window_hole_r: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                      MARValid && MARReady && !in_window(MARAddr) |=> ##[0:16] MRRValid && MRRResp == AXI_DECERR)
        else uvm_report_error("SVA_WIN", "read outside the DRAM window without DECERR");
    // Covers the a_window_hole_r property.
    a_window_hole_r_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                      MARValid && MARReady && !in_window(MARAddr) ##[1:17] MRRValid && MRRResp == AXI_DECERR);

    // Checks that a write next to the window answers DECERR.
    a_window_hole_b: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                      MAWValid && MAWReady && !in_window(MAWAddr) |=> ##[0:16] MBValid && MBResp == AXI_DECERR)
        else uvm_report_error("SVA_WIN", "write outside the DRAM window without DECERR");
    // Covers the a_window_hole_b property.
    a_window_hole_b_cover: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                      MAWValid && MAWReady && !in_window(MAWAddr) ##[1:17] MBValid && MBResp == AXI_DECERR);

    // Reads and writes both edges of the window and the sizes of the other windows, each from reset.
    initial
    begin
        logic [SOC_ADDR_WIDTH-1:0] lo;
        logic [SOC_ADDR_WIDTH-1:0] bytes;
        logic [SOC_ADDR_WIDTH-1:0] edges [6];
        lo    = SOC_ADDR_WIDTH'(SOC_DRAM_BASE);
        bytes = SOC_ADDR_WIDTH'(1) << DRAM_LOG2;
        edges = '{lo, lo - 1, lo + bytes - 1, lo + bytes, lo + 32'h0200_0000, lo + 32'h0400_0000};
        foreach (edges[i])
        begin
            rst <= 1'b0;
            repeat (2) @(posedge clk);
            rst <= 1'b1;
            @(posedge clk);
            MARAddr  <= edges[i];
            MAWAddr  <= edges[i];
            MARValid <= 1'b1;
            MAWValid <= 1'b1;
            MWValid  <= 1'b1;
            repeat (20)
            begin
                @(posedge clk);
                if (MARValid && MARReady)
                    MARValid <= 1'b0;
                if (MAWValid && MAWReady)
                    MAWValid <= 1'b0;
                if (MWValid && MWReady)
                    MWValid <= 1'b0;
            end
            if (MARValid || MAWValid || MWValid)
                uvm_report_error("SVA_WIN", "probe access was not accepted");
        end
        uvm_report_info("DIRECTED", "DIRECTED bus_dram_window", UVM_LOW);
    end

endmodule

// Used by bus_top via bind axi_decoder, once for each forwarded channel.
module decoder_payload_sva
#(
    parameter int WIDTH = 1
)
(
    input logic                  clk,
    input logic                  rst,
    input logic [3:0]            Valid,
    input logic [3:0][WIDTH-1:0] Target,
    input logic [WIDTH-1:0]      Manager
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    for (genvar t = 0; t < 4; t++)
    begin:gen_target
        // Checks that a valid target channel carries the payload of the Manager unchanged.
        a_payload: assert property (Valid[t] |-> Target[t] === Manager)
            else uvm_report_error("SVA_DEC", "decoder changed a forwarded address, control or write payload");
        // Covers a valid target channel.
        a_payload_cover: cover property (Valid[t]);
    end:gen_target

endmodule

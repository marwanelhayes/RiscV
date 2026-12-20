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
    input logic                  ClintBValid
);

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
    c_dram_ar: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramARValid && DramARReady);

    // Checks that AWVALID of DRAM only occurs for an address inside the DRAM window.
    a_dram_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramAWValid |-> in_dram(DramAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of DRAM for an address outside the DRAM window");
    // Covers an accepted AW handshake to DRAM.
    c_dram_aw: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramAWValid && DramAWReady);

    // Checks that RREADY of DRAM only occurs while DRAM is the target of the read in flight.
    a_dram_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramRReady |-> RdBusy && RdTgt == kDram)
        else uvm_report_error("SVA_DEC", "RREADY of DRAM while DRAM is not the target of the read in flight");
    // Covers an accepted R beat from DRAM.
    c_dram_r_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramRReady && DramRValid);

    // Checks that BREADY of DRAM only occurs while DRAM is the target of the write in flight.
    a_dram_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    DramBReady |-> WrBusy && WrTgt == kDram)
        else uvm_report_error("SVA_DEC", "BREADY of DRAM while DRAM is not the target of the write in flight");
    // Covers an accepted B response from DRAM.
    c_dram_b_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) DramBReady && DramBValid);

    // Checks that ARVALID of ROM only occurs for an address inside the ROM window.
    a_rom_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomARValid |-> in_rom(RomARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of ROM for an address outside the ROM window");
    // Covers an accepted AR handshake to ROM.
    c_rom_ar: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomARValid && RomARReady);

    // Checks that AWVALID of ROM only occurs for an address inside the ROM window.
    a_rom_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomAWValid |-> in_rom(RomAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of ROM for an address outside the ROM window");
    // Covers an accepted AW handshake to ROM.
    c_rom_aw: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomAWValid && RomAWReady);

    // Checks that RREADY of ROM only occurs while ROM is the target of the read in flight.
    a_rom_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomRReady |-> RdBusy && RdTgt == kRom)
        else uvm_report_error("SVA_DEC", "RREADY of ROM while ROM is not the target of the read in flight");
    // Covers an accepted R beat from ROM.
    c_rom_r_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomRReady && RomRValid);

    // Checks that BREADY of ROM only occurs while ROM is the target of the write in flight.
    a_rom_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    RomBReady |-> WrBusy && WrTgt == kRom)
        else uvm_report_error("SVA_DEC", "BREADY of ROM while ROM is not the target of the write in flight");
    // Covers an accepted B response from ROM.
    c_rom_b_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) RomBReady && RomBValid);

    // Checks that ARVALID of APB only occurs for an address inside the APB window.
    a_apb_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbARValid |-> in_apb(ApbARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of APB for an address outside the APB window");
    // Covers an accepted AR handshake to APB.
    c_apb_ar: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbARValid && ApbARReady);

    // Checks that AWVALID of APB only occurs for an address inside the APB window.
    a_apb_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbAWValid |-> in_apb(ApbAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of APB for an address outside the APB window");
    // Covers an accepted AW handshake to APB.
    c_apb_aw: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbAWValid && ApbAWReady);

    // Checks that RREADY of APB only occurs while APB is the target of the read in flight.
    a_apb_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbRReady |-> RdBusy && RdTgt == kApb)
        else uvm_report_error("SVA_DEC", "RREADY of APB while APB is not the target of the read in flight");
    // Covers an accepted R beat from APB.
    c_apb_r_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbRReady && ApbRValid);

    // Checks that BREADY of APB only occurs while APB is the target of the write in flight.
    a_apb_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ApbBReady |-> WrBusy && WrTgt == kApb)
        else uvm_report_error("SVA_DEC", "BREADY of APB while APB is not the target of the write in flight");
    // Covers an accepted B response from APB.
    c_apb_b_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ApbBReady && ApbBValid);

    // Checks that ARVALID of CLINT only occurs for an address inside the CLINT window.
    a_clint_ar_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintARValid |-> in_clint(ClintARAddr))
        else uvm_report_error("SVA_DEC", "ARVALID of CLINT for an address outside the CLINT window");
    // Covers an accepted AR handshake to CLINT.
    c_clint_ar: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintARValid && ClintARReady);

    // Checks that AWVALID of CLINT only occurs for an address inside the CLINT window.
    a_clint_aw_window: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintAWValid |-> in_clint(ClintAWAddr))
        else uvm_report_error("SVA_DEC", "AWVALID of CLINT for an address outside the CLINT window");
    // Covers an accepted AW handshake to CLINT.
    c_clint_aw: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintAWValid && ClintAWReady);

    // Checks that RREADY of CLINT only occurs while CLINT is the target of the read in flight.
    a_clint_r_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintRReady |-> RdBusy && RdTgt == kClint)
        else uvm_report_error("SVA_DEC", "RREADY of CLINT while CLINT is not the target of the read in flight");
    // Covers an accepted R beat from CLINT.
    c_clint_r_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintRReady && ClintRValid);

    // Checks that BREADY of CLINT only occurs while CLINT is the target of the write in flight.
    a_clint_b_target: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1)
                                    ClintBReady |-> WrBusy && WrTgt == kClint)
        else uvm_report_error("SVA_DEC", "BREADY of CLINT while CLINT is not the target of the write in flight");
    // Covers an accepted B response from CLINT.
    c_clint_b_ready: cover property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) ClintBReady && ClintBValid);

    // Checks that ARVALID is asserted at no more than one target.
    a_onehot_arvalid: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramARValid, RomARValid, ApbARValid, ClintARValid}))
        else uvm_report_error("SVA_DEC", "ARVALID at more than one target");

    // Checks that AWVALID is asserted at no more than one target.
    a_onehot_awvalid: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramAWValid, RomAWValid, ApbAWValid, ClintAWValid}))
        else uvm_report_error("SVA_DEC", "AWVALID at more than one target");

    // Checks that RREADY is asserted at no more than one target.
    a_onehot_rready: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramRReady, RomRReady, ApbRReady, ClintRReady}))
        else uvm_report_error("SVA_DEC", "RREADY at more than one target");

    // Checks that BREADY is asserted at no more than one target.
    a_onehot_bready: assert property (@(posedge clk) disable iff ($sampled(rst) !== 1'b1) $onehot0({DramBReady, RomBReady, ApbBReady, ClintBReady}))
        else uvm_report_error("SVA_DEC", "BREADY at more than one target");

endmodule

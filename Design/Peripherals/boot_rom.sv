// =============================================================================
// boot_rom.sv
// -----------------------------------------------------------------------------
// 4 KiB boot ROM: AXI4 read-only slave with INCR (and FIXED) bursts for I-cache
// refills; ports as risc_data_memory. The content is a constant case on the
// 32-bit word index (no file, synthesizable). On RV64 one beat holds two
// instructions, little-endian. Words that are not listed read 0.
//
// Program, valid at both XLEN:
//   0x1000: csrr  a0, mhartid     f1402573
//   0x1004: li    a1, 0           00000593   DTB is embedded by OpenSBI FW_FDT_PATH
//   0x1008: li    t0, 1           00100293
//   0x100c: slli  t0, t0, 31      01f29293   0x8000_0000, zero-extended on RV64
//   0x1010: jr    t0              00028067
//
// Responsibilities:
//   - read bursts from the ROM base; the address is taken modulo the ROM size
//   - writes are accepted (AW, every W beat) and answered with SLVERR; the PMA
//     keeps stores away (Writable = 0), so this path is unreachable behind the core
//
// ponytail: WRAP bursts are served as INCR; add wrapping if an I-cache refill uses it.
// =============================================================================
import shared_pkg::*;

module boot_rom
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4,
    parameter int ROM_LOG2   = 12 // 4 KiB boot ROM
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                            clk,
    input  logic                            rst, // active low, asynchronous

    // ─── AXI4 slave write address channel ─────────────────────────────────────
    input  logic       [ADDR_WIDTH-1:0]     MAWAddr,
    input  logic       [7:0]                MAWLen,
    input  logic       [AXI_SIZE-1:0]       MAWSize,
    input  axi_burst_t                      MAWBurst,
    input  logic                            MAWValid,
    output logic                            MAWReady,

    // ─── AXI4 slave write data channel ────────────────────────────────────────
    input  logic       [DATA_WIDTH-1:0]     MWData,
    input  logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                            MWLast,
    input  logic                            MWValid,
    output logic                            MWReady,

    // ─── AXI4 slave write response channel ────────────────────────────────────
    input  logic                            MBReady,
    output axi_resp_t                       MBResp,
    output logic                            MBValid,

    // ─── AXI4 slave read address channel ──────────────────────────────────────
    input  logic       [ADDR_WIDTH-1:0]     MARAddr,
    input  logic       [7:0]                MARLen,
    input  logic       [AXI_SIZE-1:0]       MARSize,
    input  axi_burst_t                      MARBurst,
    input  logic                            MARValid,
    output logic                            MARReady,

    // ─── AXI4 slave read data channel ─────────────────────────────────────────
    input  logic                            MRReady,
    output logic       [DATA_WIDTH-1:0]     MRRData,
    output axi_resp_t                       MRRResp,
    output logic                            MRRLast,
    output logic                            MRRValid
);

    localparam int WORDS_PER_BEAT = DATA_WIDTH / 32;
    localparam int WORD_IDX_W     = ROM_LOG2 - 2;

    logic                RdActive;              // a read burst is in progress (RValid)
    logic                WrActive;              // AW taken, W beats still due
    logic [ROM_LOG2-1:0] RAddr;                 // address of the beat on R
    logic [7:0]          RLen;
    logic [7:0]          RCnt;                  // beat number on R
    logic [AXI_SIZE-1:0] RSize;
    axi_burst_t              RBurst;
    logic [ROM_LOG2-1:0]   RAddrNext;
    logic [WORD_IDX_W-1:0] RWordIdx;            // RAddr word index
    logic [1:0]            RByteOff;            // RAddr byte offset inside a word
    logic [WORD_IDX_W-1:0] BeatWord;            // index of the first 32-bit word of the beat

    // The program, one 32-bit word per index
    function automatic logic [31:0] rom_word (input logic [WORD_IDX_W-1:0] Idx);
        case (Idx)
            'd0:     rom_word = 32'hf1402573;   // csrr  a0, mhartid
            'd1:     rom_word = 32'h00000593;   // li    a1, 0
            'd2:     rom_word = 32'h00100293;   // li    t0, 1
            'd3:     rom_word = 32'h01f29293;   // slli  t0, t0, 31
            'd4:     rom_word = 32'h00028067;   // jr    t0
            default: rom_word = 32'h00000000;
        endcase
    endfunction:rom_word

    always_comb
    begin
        RWordIdx = RAddr[ROM_LOG2-1:2];
        RByteOff = RAddr[1:0];
        BeatWord = RWordIdx & ~WORD_IDX_W'(WORDS_PER_BEAT - 1);
        if (RBurst == FIXED)
            RAddrNext = RAddr;
        else
            RAddrNext = RAddr + (ROM_LOG2'(1) << RSize);
    end

    always_comb
    begin
        for (int w = 0; w < WORDS_PER_BEAT; w++)
        begin
            MRRData[32*w +: 32] = rom_word(BeatWord | WORD_IDX_W'(w));
        end
    end

    always_comb
    begin
        MRRValid = RdActive;
        MRRResp  = AXI_OKAY;
        MRRLast  = (RCnt == RLen);
        MARReady = !RdActive;
        MAWReady = !WrActive && !MBValid;
        MWReady  = WrActive;
        MBResp   = AXI_SLVERR;
    end

    // ─── Control (reset) ──────────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            RdActive <= 1'b0;
            WrActive <= 1'b0;
            MBValid  <= 1'b0;
        end
        else
        begin
            if (MARValid && MARReady)
                RdActive <= 1'b1;
            else if (MRRValid && MRReady && MRRLast)
                RdActive <= 1'b0;

            if (MAWValid && MAWReady)
                WrActive <= 1'b1;
            else if (MWValid && MWReady && MWLast)
                WrActive <= 1'b0;

            if (MWValid && MWReady && MWLast)
                MBValid <= 1'b1;
            else if (MBValid && MBReady)
                MBValid <= 1'b0;
        end
    end

    // ─── Read burst registers (no reset; read behind RdActive) ───────────────
    always_ff @(posedge clk)
    begin
        if (MARValid && MARReady)
        begin
            RAddr  <= MARAddr[ROM_LOG2-1:0];
            RLen   <= MARLen;
            RSize  <= MARSize;
            RBurst <= MARBurst;
            RCnt   <= 8'd0;
        end
        else if (MRRValid && MRReady)
        begin
            RAddr <= RAddrNext;
            RCnt  <= RCnt + 8'd1;
        end
    end

    // ─── Unused AXI fields ────────────────────────────────────────────────────
    // Write payload (writes only fail), address bits above the ROM, RAddr byte bits inside a word
    logic unused_bits;

    always_comb
    begin
        unused_bits = ^{MAWAddr, MAWLen, MAWSize, MAWBurst, MWData, MWStrb, MARAddr[ADDR_WIDTH-1:ROM_LOG2], RByteOff};
    end

endmodule

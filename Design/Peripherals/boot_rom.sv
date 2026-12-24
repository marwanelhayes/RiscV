import shared_pkg::*;

// Instantiated in riscv_soc and in bus_top as Rom.
module boot_rom
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4,
    parameter int ROM_LOG2   = 12
)
(
    input  logic                  clk,
    input  logic                  rst,

    input  logic [ADDR_WIDTH-1:0] MAWAddr,
    input  logic [7:0]            MAWLen,
    input  logic [AXI_SIZE-1:0]   MAWSize,
    input  axi_burst_t            MAWBurst,
    input  logic                  MAWValid,
    output logic                  MAWReady,

    input  logic [DATA_WIDTH-1:0] MWData,
    input  logic [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                  MWLast,
    input  logic                  MWValid,
    output logic                  MWReady,

    input  logic                  MBReady,
    output axi_resp_t             MBResp,
    output logic                  MBValid,

    input  logic [ADDR_WIDTH-1:0] MARAddr,
    input  logic [7:0]            MARLen,
    input  logic [AXI_SIZE-1:0]   MARSize,
    input  axi_burst_t            MARBurst,
    input  logic                  MARValid,
    output logic                  MARReady,

    input  logic                  MRReady,
    output logic [DATA_WIDTH-1:0] MRRData,
    output axi_resp_t             MRRResp,
    output logic                  MRRLast,
    output logic                  MRRValid
);

    localparam int WORDS_PER_BEAT = DATA_WIDTH / 32;
    localparam int WORD_IDX_W     = ROM_LOG2 - 2;

    logic                    RdActive;
    logic                    WrActive;
    logic [ROM_LOG2-1:0] RAddr;
    logic [7:0]              RLen;
    logic [7:0]              RCnt;
    logic [AXI_SIZE-1:0]     RSize;
    axi_burst_t              RBurst;
    logic [ROM_LOG2-1:0] RAddrNext;
    logic [ROM_LOG2-1:0] RAddrStep;
    logic [ROM_LOG2-1:0] WrapMask;
    logic [WORD_IDX_W-1:0]   RWordIdx;
    logic [1:0]              RByteOff;
    logic [WORD_IDX_W-1:0]   BeatWord;

    // Returns the constant boot program, one 32-bit word per index, with zero beyond its end.
    function automatic logic [31:0] rom_word (input logic [WORD_IDX_W-1:0] Idx);
        // Selects the program word of the index.
        case (Idx)
            'd0:     rom_word = 32'hf1402573;
            'd1:     rom_word = 32'h00000593;
            'd2:     rom_word = 32'h00100293;
            'd3:     rom_word = 32'h01f29293;
            'd4:     rom_word = 32'h00028067;
            default: rom_word = 32'h00000000;
        endcase
    endfunction:rom_word

    // Derives the read word index, byte offset, beat base word and the next burst address.
    always_comb
    begin
        RWordIdx = RAddr[ROM_LOG2-1:2];
        RByteOff = RAddr[1:0];
        BeatWord = RWordIdx & ~WORD_IDX_W'(WORDS_PER_BEAT - 1);
        RAddrStep = RAddr + (ROM_LOG2'(1) << RSize);
        WrapMask = (ROM_LOG2'(RLen) << RSize) | ((ROM_LOG2'(1) << RSize) - ROM_LOG2'(1));
        if (RBurst == FIXED)
            RAddrNext = RAddr;
        else if (RBurst == WRAP)
            RAddrNext = (RAddr & ~WrapMask) | (RAddrStep & WrapMask);
        else
            RAddrNext = RAddrStep;
    end

    // Reads each word of the data beat from the program.
    always_comb
    begin
        for (int w = 0; w < WORDS_PER_BEAT; w++)
        begin
            MRRData[32*w +: 32] = rom_word(BeatWord | WORD_IDX_W'(w));
        end
    end

    // Drives the read response channel and the address-channel readiness from the burst state.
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

    // Registers the read and write active flags and the write response valid.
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

    // Registers the read burst address, length, beat count and size, read only behind RdActive.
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

    logic unused_bits;

    // Consumes the write channel and address bits that the ROM ignores.
    always_comb
    begin
        unused_bits = ^{MAWAddr, MAWLen, MAWSize, MAWBurst, MWData, MWStrb, MARAddr[ADDR_WIDTH-1:ROM_LOG2], RByteOff};
    end

endmodule

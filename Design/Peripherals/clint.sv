import shared_pkg::*;

// Instantiated in riscv_soc as Clint.
module clint
(
    input  logic                clk,
    input  logic                rst,
    input  logic                rtc_i,
    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic                PSplit,
    input  logic [15:0]         PAddr,
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,
    output logic                PSlvErr,
    output logic                MTimerIrq,
    output logic                MSoftIrq,
    output logic [63:0]         MTime
);

    localparam int OFF_W = 16;

    typedef enum logic [OFF_W-3:0] {
        MSIP_WORD   = 14'h0000,
        MTIMECMP_LO = 14'h1000,
        MTIMECMP_HI = 14'h1001,
        MTIME_LO    = 14'h2FFE,
        MTIME_HI    = 14'h2FFF
    } word_offset_t;

    logic              MsipBit;
    logic [63:0]       TimeCmp;
    logic [63:0]       TimeCnt;
    logic [31:0]       Hold;
    logic [3:0]        HoldStrb;
    logic [2:0]        RtcSync;

    logic [OFF_W-3:0]  Word;
    logic              Access;
    logic              WriteEn;
    logic              ReadEn;
    logic              Tick;
    logic [31:0]       TimeCmpLo;
    logic [31:0]       TimeCmpHi;
    logic [31:0]       TimeCntLo;
    logic [31:0]       TimeCntHi;
    logic              MsipWr;
    logic              MsipStrb;
    logic [31:0]       TimeCntHiRead;
    logic [31:0]       TimeCmpLoCommit;
    logic [31:0]       TimeCntLoCommit;

    // Decodes the APB access, splits the 64-bit registers into words and selects the held word for a split access.
    always_comb
    begin
        Word      = PAddr[OFF_W-1:2];
        TimeCmpLo = TimeCmp[31:0];
        TimeCmpHi = TimeCmp[63:32];
        TimeCntLo = TimeCnt[31:0];
        TimeCntHi = TimeCnt[63:32];
        MsipWr    = PWData[0];
        MsipStrb  = PStrb[0];
        Access    = PSel && PEnable;
        WriteEn   = Access && PWrite;
        ReadEn    = Access && !PWrite;
        Tick      = RtcSync[1] && !RtcSync[2];
        TimeCntHiRead   = TimeCntHi;
        TimeCmpLoCommit = TimeCmpLo;
        TimeCntLoCommit = TimeCntLo;
        if (PSplit)
        begin
            TimeCntHiRead   = Hold;
            TimeCmpLoCommit = Hold;
            TimeCntLoCommit = merge(TimeCntLo, Hold, HoldStrb);
        end
    end

    // Drives the interrupt lines and the time output (ACLINT MTIMER: interrupt while mtime >= mtimecmp, unsigned).
    always_comb
    begin
        PReady    = 1'b1;
        PSlvErr   = 1'b0;
        MTime     = TimeCnt;
        MSoftIrq  = MsipBit;
        MTimerIrq = (TimeCnt >= TimeCmp);
    end

    // Replaces the strobed bytes of Old with New (AMBA APB PSTRB).
    function automatic logic [31:0] merge(input logic [31:0] Old, input logic [31:0] New, input logic [3:0] Strb);
        logic [31:0] Out;
        Out = Old;
        for (int b = 0; b < 4; b++)
        begin
            if (Strb[b])
            begin
                Out[8*b +: 8] = New[8*b +: 8];
            end
        end
        return Out;
    endfunction

    // Returns the addressed word; the upper half of a split mtime read returns the word held at its lower half.
    always_comb
    begin
        PRData = '0;
        if (PSel && !PWrite)
        begin
            // Selects the register word of the read.
            case (word_offset_t'(Word))
                MSIP_WORD:   PRData = {31'b0, MsipBit};
                MTIMECMP_LO: PRData = TimeCmpLo;
                MTIMECMP_HI: PRData = TimeCmpHi;
                MTIME_LO:    PRData = TimeCntLo;
                MTIME_HI:    PRData = TimeCntHiRead;
                default:     PRData = '0;
            endcase
        end
    end

    // Samples rtc_i through two flops and keeps the previous sample for the rising-edge tick.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            RtcSync <= '1;
        end
        else
        begin
            RtcSync <= {RtcSync[1:0], rtc_i};
        end
    end

    // Holds the upper mtime word for a split read or the low-beat data for a split write.
    always_ff @(posedge clk)
    begin
        if (ReadEn && PSplit && word_offset_t'(Word) == MTIME_LO)
        begin
            Hold <= TimeCntHi;
        end
        else if (WriteEn && PSplit && word_offset_t'(Word) == MTIMECMP_LO)
        begin
            Hold <= merge(TimeCmpLo, PWData, PStrb);
        end
        else if (WriteEn && PSplit && word_offset_t'(Word) == MTIME_LO)
        begin
            {Hold, HoldStrb} <= {PWData, PStrb};
        end
    end

    // Updates msip, mtimecmp and mtime; a split write commits both words at its upper half, and a write to mtime replaces that clock's tick.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            MsipBit <= 1'b0;
            TimeCmp <= '1;
            TimeCnt <= '0;
        end
        else
        begin
            if (WriteEn && word_offset_t'(Word) == MSIP_WORD && MsipStrb)
            begin
                MsipBit <= MsipWr;
            end
            if (WriteEn && !PSplit && word_offset_t'(Word) == MTIMECMP_LO)
            begin
                TimeCmp <= {TimeCmpHi, merge(TimeCmpLo, PWData, PStrb)};
            end
            if (WriteEn && word_offset_t'(Word) == MTIMECMP_HI)
            begin
                TimeCmp <= {merge(TimeCmpHi, PWData, PStrb), TimeCmpLoCommit};
            end
            if (WriteEn && !PSplit && word_offset_t'(Word) == MTIME_LO)
            begin
                TimeCnt <= {TimeCntHi, merge(TimeCntLo, PWData, PStrb)};
            end
            else if (WriteEn && word_offset_t'(Word) == MTIME_HI)
            begin
                TimeCnt <= {merge(TimeCntHi, PWData, PStrb), TimeCntLoCommit};
            end
            else if (Tick)
            begin
                TimeCnt <= TimeCnt + 64'd1;
            end
        end
    end

endmodule

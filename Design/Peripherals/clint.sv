// =============================================================================
// clint.sv
// -----------------------------------------------------------------------------
// Core-local interruptor: RISC-V ACLINT v1.0 MSWI (one hart) + MTIMER (one hart)
// in the SiFive CLINT layout, behind an APB4 slave port (AMBA APB IHI 0024,
// 32-bit data, no wait states, no errors).
//
// Registers (offsets inside the 64 KiB device; the offsets in between read 0 and
// ignore writes):
//   0x0000 msip        bit 0 -> MSoftIrq, bits 31:1 read 0
//   0x4000 mtimecmp lo reset all ones (no interrupt out of reset)
//   0x4004 mtimecmp hi reset all ones
//   0xBFF8 mtime lo    reset 0, +1 every TIMEBASE_DIV clocks
//   0xBFFC mtime hi    reset 0
//
// Responsibilities:
//   - Byte-strobe writes: only the strobed bytes change (APB4 PSTRB)
//   - MTimerIrq = (mtime >= mtimecmp), unsigned 64-bit (ACLINT MTIMER)
//   - A write to mtime replaces the tick of that clock (the tick is dropped)
//   - The tick divider free-runs from reset; a write does not restart it
// =============================================================================
import shared_pkg::*;

module clint
#(
    parameter int TIMEBASE_DIV = 1
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                clk,
    input  logic                rst,            // active low, asynchronous

    // ─── APB4 slave port ──────────────────────────────────────────────────────
    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic [15:0]         PAddr,          // offset inside the device
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,         // always 1 (no wait states)
    output logic                PSlvErr,        // always 0: unmapped offsets read 0, writes ignored

    // ─── Interrupts and time ──────────────────────────────────────────────────
    output logic                MTimerIrq,
    output logic                MSoftIrq,
    output logic [63:0]         MTime
);

    localparam int OFF_W = 16;
    localparam int DIV_W = (TIMEBASE_DIV > 1) ? $clog2(TIMEBASE_DIV) : 1;

    // Word offsets (PAddr[15:2])
    localparam logic [OFF_W-3:0] MSIP_WORD     = 14'h0000;
    localparam logic [OFF_W-3:0] MTIMECMP_LO   = 14'h1000;     // 0x4000
    localparam logic [OFF_W-3:0] MTIMECMP_HI   = 14'h1001;     // 0x4004
    localparam logic [OFF_W-3:0] MTIME_LO      = 14'h2FFE;     // 0xBFF8
    localparam logic [OFF_W-3:0] MTIME_HI      = 14'h2FFF;     // 0xBFFC

    // ─── Registers ────────────────────────────────────────────────────────────
    logic              MsipBit;
    logic [63:0]       TimeCmp;
    logic [63:0]       TimeCnt;
    logic [DIV_W-1:0]  DivCnt;                  // clocks since the last tick

    // ─── Bus decode ───────────────────────────────────────────────────────────
    logic [OFF_W-3:0]  Word;
    logic              Access;
    logic              WriteEn;
    logic              Tick;
    logic [1:0]        ByteOff;                 // PAddr byte offset inside a word
    logic [31:0]       TimeCmpLo;               // mtimecmp lo/hi words
    logic [31:0]       TimeCmpHi;
    logic [31:0]       TimeCntLo;               // mtime lo/hi words
    logic [31:0]       TimeCntHi;
    logic              MsipWr;                  // PWData bit 0: msip
    logic              MsipStrb;                // PStrb byte 0

    always_comb
    begin
        ByteOff   = PAddr[1:0];
        Word      = PAddr[OFF_W-1:2];
        TimeCmpLo = TimeCmp[31:0];
        TimeCmpHi = TimeCmp[63:32];
        TimeCntLo = TimeCnt[31:0];
        TimeCntHi = TimeCnt[63:32];
        MsipWr    = PWData[0];
        MsipStrb  = PStrb[0];
        Access    = PSel && PEnable;
        WriteEn   = Access && PWrite;
        Tick      = (DivCnt == DIV_W'(TIMEBASE_DIV - 1));
    end

    logic unused_bits;

    always_comb
    begin
        unused_bits = ^ByteOff;                 // word-aligned accesses only
    end

    always_comb
    begin
        PReady    = 1'b1;
        PSlvErr   = 1'b0;
        MTime     = TimeCnt;
        MSoftIrq  = MsipBit;
        MTimerIrq = (TimeCnt >= TimeCmp);
    end

    // Replace the strobed bytes of Old with New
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

    // ─── Read ─────────────────────────────────────────────────────────────────
    always_comb
    begin
        PRData = '0;
        if (PSel && !PWrite)
        begin
            case (Word)
                MSIP_WORD:   PRData = {31'b0, MsipBit};
                MTIMECMP_LO: PRData = TimeCmpLo;
                MTIMECMP_HI: PRData = TimeCmpHi;
                MTIME_LO:    PRData = TimeCntLo;
                MTIME_HI:    PRData = TimeCntHi;
                default:     PRData = '0;
            endcase
        end
    end

    // ─── Registers ────────────────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            MsipBit <= 1'b0;
            TimeCmp <= '1;
            TimeCnt <= '0;
            DivCnt  <= '0;
        end
        else
        begin
            if (Tick)
                DivCnt <= '0;
            else
                DivCnt <= DivCnt + 1'b1;
            if (WriteEn && Word == MSIP_WORD && MsipStrb)
            begin
                MsipBit <= MsipWr;
            end
            if (WriteEn && Word == MTIMECMP_LO)
            begin
                TimeCmp <= {TimeCmpHi, merge(TimeCmpLo, PWData, PStrb)};
            end
            if (WriteEn && Word == MTIMECMP_HI)
            begin
                TimeCmp <= {merge(TimeCmpHi, PWData, PStrb), TimeCmpLo};
            end
            if (WriteEn && Word == MTIME_LO)
            begin
                TimeCnt <= {TimeCntHi, merge(TimeCntLo, PWData, PStrb)};
            end
            else if (WriteEn && Word == MTIME_HI)
            begin
                TimeCnt <= {merge(TimeCntHi, PWData, PStrb), TimeCntLo};
            end
            else if (Tick)
            begin
                TimeCnt <= TimeCnt + 64'd1;
            end
        end
    end

endmodule

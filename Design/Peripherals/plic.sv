// =============================================================================
// plic.sv
// -----------------------------------------------------------------------------
// Platform-level interrupt controller (RISC-V PLIC v1.0.0), APB4 slave.
// 31 level-sensitive sources, PRIO_W priority bits, two contexts of hart 0:
// context 0 = M mode -> MExtIrq (mip.MEIP), context 1 = S mode -> SExtIrq (mip.SEIP).
// Register map (offsets, PLIC spec ch. 3-9):
//   0x000004 + 4*(id-1)  priority of source id (WARL, upper bits read 0; id 0 reserved)
//   0x001000             pending bits (read-only, bit 0 reserved)
//   0x002000 + 0x80*c    enable bits of context c
//   0x200000 + 0x1000*c  priority threshold of context c
//   0x200004 + 0x1000*c  claim (read) / complete (write) of context c
// Any other offset reads 0 and ignores writes (no PSLVERR).
//
// Responsibilities:
//   - Gateway per source: pending is set while the line is high and the source
//     is not in flight; a claim sets in flight, a complete clears it
//   - Claim: highest priority pending source enabled for the context with
//     priority > 0, ties to the lowest ID, threshold not applied; clears its pending bit
//   - Complete: silently ignored unless the ID is enabled for that context
//   - EIP[c] = some source pending, enabled for c and priority > threshold[c]
//   - The claim side effect fires only in the APB access cycle (PSel && PEnable)
// =============================================================================
import shared_pkg::*;

module plic
#(
    parameter int SOURCES = 31,
    parameter int PRIO_W  = 3,
    parameter int OFF_W   = 26
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                clk,
    input  logic                rst,            // active low, asynchronous

    // ─── APB4 slave port ──────────────────────────────────────────────────────
    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic [OFF_W-1:0]    PAddr,          // offset inside the device
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,         // always 1 (no wait states)
    output logic                PSlvErr,        // always 0: unmapped offsets read 0, writes ignored

    // ─── Interrupt lines ──────────────────────────────────────────────────────
    input  logic [SOURCES:1]    IrqSources,     // device lines, level sensitive
    output logic                MExtIrq,        // context 0
    output logic                SExtIrq         // context 1
);

    localparam int ID_W          = $clog2(SOURCES + 1);

    localparam int CTX           = 2;           // Two contexts: 0 = M mode, 1 = S mode
    localparam int PENDING_OFF   = 32'h001000;
    localparam int ENABLE_OFF    = 32'h002000;
    localparam int ENABLE_STRIDE = 32'h80;
    localparam int THRESH_OFF    = 32'h200000;
    localparam int CLAIM_OFF     = 32'h200004;
    localparam int CTX_STRIDE    = 32'h1000;

    // ─── State ────────────────────────────────────────────────────────────────
    logic [SOURCES:1]  Pending;                 // gateway forwarded, not yet claimed
    logic [SOURCES:1]  InFlight;                // claimed, not yet completed
    logic [SOURCES:1]  Enable    [CTX];
    logic [PRIO_W-1:0] Threshold [CTX];
    logic [PRIO_W-1:0] Prio      [1:SOURCES];

    // ─── APB decode ───────────────────────────────────────────────────────────
    logic [OFF_W-3:0]   WordIdx;                // PAddr word index
    logic [1:0]         ByteOff;                // PAddr byte offset inside a word
    logic [OFF_W-ID_W-3:0] PrioHigh;            // PAddr bits above a priority register ID
    logic [OFF_W-1:0]   WordAddr;               // word-aligned offset
    logic [ID_W-1:0]    PrioIdx;                // source ID of a priority access
    logic               PrioRegion;             // offset 0x00 .. 0x7C
    logic               Access;                 // APB access phase
    logic               WriteAccess;
    logic               ReadAccess;
    logic               PendingHit;
    logic [CTX-1:0]     EnableHit;
    logic [CTX-1:0]     ThresholdHit;
    logic [CTX-1:0]     ClaimHit;

    always_comb
    begin
        WordIdx     = PAddr[OFF_W-1:2];
        ByteOff     = PAddr[1:0];
        PrioIdx     = PAddr[ID_W+1:2];
        PrioHigh    = PAddr[OFF_W-1:ID_W+2];
        WordAddr    = {WordIdx, 2'b00};
        PrioRegion  = (PrioHigh == '0);
        Access      = PSel && PEnable;
        WriteAccess = Access && PWrite;
        ReadAccess  = Access && !PWrite;
        PendingHit  = (WordAddr == OFF_W'(PENDING_OFF));
    end

    always_comb
    begin
        for (int c = 0; c < CTX; c++)
        begin
            EnableHit[c]    = (WordAddr == OFF_W'(ENABLE_OFF + c * ENABLE_STRIDE));
            ThresholdHit[c] = (WordAddr == OFF_W'(THRESH_OFF + c * CTX_STRIDE));
            ClaimHit[c]     = (WordAddr == OFF_W'(CLAIM_OFF + c * CTX_STRIDE));
        end
    end

    // Byte-strobe merge of a write into the old register value (APB4 PSTRB)
    function automatic logic [31:0] strb_merge (input logic [31:0] Old, input logic [3:0] Strb);
        logic [31:0] Merged;
        Merged = Old;
        for (int b = 0; b < 4; b++)
        begin
            if (Strb[b])
                Merged[8*b +: 8] = PWData[8*b +: 8];
        end
        return Merged;
    endfunction

    // ─── Claim and notification ───────────────────────────────────────────────
    logic [ID_W-1:0]   ClaimId [CTX];           // what a claim read returns
    logic [PRIO_W-1:0] BestPrio;
    logic [CTX-1:0]    Eip;

    always_comb
    begin
        Eip = '0;
        for (int c = 0; c < CTX; c++)
        begin
            ClaimId[c] = '0;
            BestPrio   = '0;
            for (int id = 1; id <= SOURCES; id++)
            begin
                if (Pending[id] && Enable[c][id] && Prio[id] > BestPrio)    // strict >: lowest ID wins a tie
                begin
                    BestPrio   = Prio[id];
                    ClaimId[c] = ID_W'(id);
                end
                if (Pending[id] && Enable[c][id] && Prio[id] > Threshold[c])
                begin
                    Eip[c] = 1'b1;
                end
            end
        end
    end

    always_comb
    begin
        MExtIrq = Eip[0];
        SExtIrq = Eip[1];
    end

    // ─── Gateway events of this cycle ─────────────────────────────────────────
    logic [31:0]      CompleteData;             // write data of a claim/complete write
    logic [SOURCES:1] ClaimMask;                // sources claimed at the end of this cycle
    logic [SOURCES:1] CompleteMask;             // sources completed at the end of this cycle

    always_comb
    begin
        CompleteData = strb_merge(32'd0, PStrb);    // always_comb: the function reads PWData
    end

    always_comb
    begin
        ClaimMask    = '0;
        CompleteMask = '0;
        for (int c = 0; c < CTX; c++)
        begin
            for (int id = 1; id <= SOURCES; id++)
            begin
                if (ReadAccess && ClaimHit[c] && ClaimId[c] == ID_W'(id))
                begin
                    ClaimMask[id] = 1'b1;
                end
                if (WriteAccess && ClaimHit[c] && CompleteData == 32'(id) && Enable[c][id])
                begin
                    CompleteMask[id] = 1'b1;    // ignored unless enabled for this context (PLIC spec 7)
                end
            end
        end
    end

    // ─── Register read ────────────────────────────────────────────────────────
    always_comb
    begin
        PRData  = '0;
        PReady  = 1'b1;
        PSlvErr = 1'b0;
        if (PendingHit)
        begin
            PRData = 32'({Pending, 1'b0});
        end
        for (int id = 1; id <= SOURCES; id++)
        begin
            if (PrioRegion && PrioIdx == ID_W'(id))
            begin
                PRData = 32'(Prio[id]);
            end
        end
        for (int c = 0; c < CTX; c++)
        begin
            if (EnableHit[c])
            begin
                PRData = 32'({Enable[c], 1'b0});
            end
            if (ThresholdHit[c])
            begin
                PRData = 32'(Threshold[c]);
            end
            if (ClaimHit[c])
            begin
                PRData = 32'(ClaimId[c]);
            end
        end
    end

    // ─── Registers ────────────────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            Pending  <= '0;
            InFlight <= '0;
            for (int c = 0; c < CTX; c++)
            begin
                Enable[c]    <= '0;
                Threshold[c] <= '0;
            end
            for (int id = 1; id <= SOURCES; id++)
            begin
                Prio[id] <= '0;
            end
        end
        else
        begin
            // Claim wins over the gateway set: pending clears, in flight blocks the next set
            Pending  <= (Pending | (IrqSources & ~InFlight)) & ~ClaimMask;
            InFlight <= (InFlight | ClaimMask) & ~CompleteMask;
            for (int c = 0; c < CTX; c++)
            begin
                if (WriteAccess && EnableHit[c])
                begin
                    Enable[c] <= SOURCES'(strb_merge({Enable[c], 1'b0}, PStrb) >> 1);
                end
                if (WriteAccess && ThresholdHit[c])
                begin
                    Threshold[c] <= PRIO_W'(strb_merge(32'(Threshold[c]), PStrb));
                end
            end
            for (int id = 1; id <= SOURCES; id++)
            begin
                if (WriteAccess && PrioRegion && PrioIdx == ID_W'(id))
                begin
                    Prio[id] <= PRIO_W'(strb_merge(32'(Prio[id]), PStrb));
                end
            end
        end
    end

    logic unused_bits;

    always_comb
    begin
        unused_bits = ^ByteOff;
    end

endmodule

import shared_pkg::*;

// Instantiated in riscv_soc as Plic and in plic_top as DUT.
module plic
#(
    parameter int SOURCES = 31,
    parameter int PRIO_W  = 3,
    parameter int OFF_W   = 26
)
(
    input  logic                clk,
    input  logic                rst,

    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic [OFF_W-1:0]    PAddr,
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,
    output logic                PSlvErr,

    input  logic [SOURCES:1]    IrqSources,
    output logic                MExtIrq,
    output logic                SExtIrq
);

    localparam int ID_W          = $clog2(SOURCES + 1);

    localparam int CTX           = 2;
    localparam int PENDING_OFF   = 32'h001000;
    localparam int ENABLE_OFF    = 32'h002000;
    localparam int ENABLE_STRIDE = 32'h80;
    localparam int THRESH_OFF    = 32'h200000;
    localparam int CLAIM_OFF     = 32'h200004;
    localparam int CTX_STRIDE    = 32'h1000;

    logic [SOURCES:1]  Pending;
    logic [SOURCES:1]  InFlight;
    logic [SOURCES:1]  Enable    [CTX];
    logic [PRIO_W-1:0] Threshold [CTX];
    logic [PRIO_W-1:0] Prio      [1:SOURCES];

    logic [OFF_W-3:0]   WordIdx;
    logic [1:0]         ByteOff;
    logic [OFF_W-ID_W-3:0] PrioHigh;
    logic [OFF_W-1:0]   WordAddr;
    logic [ID_W-1:0]    PrioIdx;
    logic               PrioRegion;
    logic               Access;
    logic               WriteAccess;
    logic               ReadAccess;
    logic               PendingHit;
    logic [CTX-1:0]     EnableHit;
    logic [CTX-1:0]     ThresholdHit;
    logic [CTX-1:0]     ClaimHit;

    // Decodes the APB address into word index, byte offset, priority index and the access type.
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

    // Decodes which context enable, threshold and claim register the address selects.
    always_comb
    begin
        for (int c = 0; c < CTX; c++)
        begin
            EnableHit[c]    = (WordAddr == OFF_W'(ENABLE_OFF + c * ENABLE_STRIDE));
            ThresholdHit[c] = (WordAddr == OFF_W'(THRESH_OFF + c * CTX_STRIDE));
            ClaimHit[c]     = (WordAddr == OFF_W'(CLAIM_OFF + c * CTX_STRIDE));
        end
    end

    // Merges the written bytes into the old register value under the APB4 PSTRB byte strobes.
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

    logic [ID_W-1:0]   ClaimId [CTX];
    logic [PRIO_W-1:0] BestPrio;
    logic [CTX-1:0]    Eip;

    // Selects the highest-priority enabled pending source of each context and raises its interrupt pending bit when a source priority exceeds the threshold.
    always_comb
    begin
        Eip = '0;
        for (int c = 0; c < CTX; c++)
        begin
            ClaimId[c] = '0;
            BestPrio   = '0;
            for (int id = 1; id <= SOURCES; id++)
            begin
                if (Pending[id] && Enable[c][id] && Prio[id] > BestPrio)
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

    // Drives the machine and supervisor external interrupt outputs from the context pending bits.
    always_comb
    begin
        MExtIrq = Eip[0];
        SExtIrq = Eip[1];
    end

    logic [31:0]      CompleteData;
    logic [SOURCES:1] ClaimMask;
    logic [SOURCES:1] CompleteMask;

    // Takes the interrupt completion identifier from the written data.
    always_comb
    begin
        CompleteData = strb_merge(32'd0, PStrb);
    end

    // Decodes a claim read and a completion write into per-source claim and complete masks.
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
                    CompleteMask[id] = 1'b1;
                end
            end
        end
    end

    // Returns the register selected by the APB read address and flags an unmapped access.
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

    // Updates the pending, in-flight, priority, enable and threshold registers on reset and on APB writes, claims and completions.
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

    // Consumes the byte offset bits that the register decode ignores.
    always_comb
    begin
        unused_bits = ^ByteOff;
    end

endmodule

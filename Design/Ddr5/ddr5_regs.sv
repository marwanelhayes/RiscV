import ddr5_pkg::*;

// Instantiated in ddr5_ctrl.
module ddr5_regs
(
    input  logic        PClk,
    input  logic        PRst,

    input  logic        PSel,
    input  logic        PEnable,
    input  logic        PWrite,
    input  logic [11:0] PAddr,
    input  logic [31:0] PWData,
    input  logic [3:0]  PStrb,
    output logic [31:0] PRData,
    output logic        PReady,
    output logic        PSlvErr,

    output timing_t     Timing,
    output logic        Start,
    output logic        SlowRef,
    input  logic [3:0]  StateGray
);

    localparam logic [11:0] ADDR_CTRL    = 12'h000;
    localparam logic [11:0] ADDR_STATUS  = 12'h004;
    localparam logic [11:0] ADDR_REFRESH = 12'h008;
    localparam logic [11:0] ADDR_TINIT1  = 12'h010;
    localparam logic [11:0] ADDR_TINIT3  = 12'h014;
    localparam logic [11:0] ADDR_TINIT4  = 12'h018;
    localparam logic [11:0] ADDR_TXPR    = 12'h01C;
    localparam logic [11:0] ADDR_TMRW    = 12'h020;
    localparam logic [11:0] ADDR_TMRD    = 12'h024;
    localparam logic [11:0] ADDR_TZQCAL  = 12'h028;
    localparam logic [11:0] ADDR_TZQLAT  = 12'h02C;
    localparam logic [11:0] ADDR_TDLLK   = 12'h030;
    localparam logic [11:0] ADDR_TRCD    = 12'h040;
    localparam logic [11:0] ADDR_TRC     = 12'h044;
    localparam logic [11:0] ADDR_TRDA    = 12'h048;
    localparam logic [11:0] ADDR_TWRA    = 12'h04C;
    localparam logic [11:0] ADDR_TWTRL   = 12'h050;
    localparam logic [11:0] ADDR_TWTRS   = 12'h054;
    localparam logic [11:0] ADDR_TRFC1   = 12'h058;
    localparam logic [11:0] ADDR_TREFI   = 12'h05C;
    localparam logic [3:0]  STATE_READY  = 4'd11;

    logic [3:0]  StateGraySync;
    logic [3:0]  StateCode;
    logic        Ready;
    logic        Mapped;
    logic [20:0] RegValue;
    logic [20:0] ByteMask;
    logic [20:0] Merged;
    logic        SetupPhase;
    logic        SlvErrNext;
    logic [31:0] RDataNext;
    logic        WriteEn;
    logic        unused_bits;

    ddr5_sync #(.WIDTH(4)) StateSync
    (
        .Clk(PClk),
        .Rst(PRst),
        .In(StateGray),
        .Out(StateGraySync)
    );

    // Decodes the Gray state code and the ready flag.
    always_comb
    begin
        StateCode = {StateGraySync[3], ^StateGraySync[3:2], ^StateGraySync[3:1], ^StateGraySync};
        Ready     = StateCode == STATE_READY;
    end

    // Selects the value of the addressed register and flags an unmapped or unaligned address.
    always_comb
    begin
        Mapped   = 1'b1;
        RegValue = '0;
        // Maps each register address to its value.
        case (PAddr)
            ADDR_CTRL:    RegValue = 21'(Start);
            ADDR_STATUS:  RegValue = 21'({StateCode, 3'b000, Ready});
            ADDR_REFRESH: RegValue = 21'(SlowRef);
            ADDR_TINIT1:  RegValue = Timing.TInit1;
            ADDR_TINIT3:  RegValue = Timing.TInit3;
            ADDR_TINIT4:  RegValue = Timing.TInit4;
            ADDR_TXPR:    RegValue = 21'(Timing.TXpr);
            ADDR_TMRW:    RegValue = 21'(Timing.TMrw);
            ADDR_TMRD:    RegValue = 21'(Timing.TMrd);
            ADDR_TZQCAL:  RegValue = 21'(Timing.TZqCal);
            ADDR_TZQLAT:  RegValue = 21'(Timing.TZqLat);
            ADDR_TDLLK:   RegValue = 21'(Timing.TDllk);
            ADDR_TRCD:    RegValue = 21'(Timing.TRcd);
            ADDR_TRC:     RegValue = 21'(Timing.TRc);
            ADDR_TRDA:    RegValue = 21'(Timing.TRdA);
            ADDR_TWRA:    RegValue = 21'(Timing.TWrA);
            ADDR_TWTRL:   RegValue = 21'(Timing.TWtrL);
            ADDR_TWTRS:   RegValue = 21'(Timing.TWtrS);
            ADDR_TRFC1:   RegValue = 21'(Timing.TRfc1);
            ADDR_TREFI:   RegValue = 21'(Timing.TRefi);
            default:      Mapped = 1'b0;
        endcase
    end

    // Decides the response of the transfer in its setup phase.
    always_comb
    begin
        SetupPhase = PSel && !PEnable;
        SlvErrNext = 1'b0;
        RDataNext  = '0;
        if (SetupPhase)
        begin
            SlvErrNext = !Mapped || (PWrite && ((PAddr == ADDR_STATUS) || (Start && (PAddr != ADDR_REFRESH))));
            if (!PWrite && !SlvErrNext)
            begin
                RDataNext = 32'(RegValue);
            end
        end
    end

    // Merges the strobed bytes of a legal write into the addressed register value.
    always_comb
    begin
        PReady   = 1'b1;
        WriteEn  = PSel && PEnable && PWrite && !PSlvErr;
        ByteMask = {{5{PStrb[2]}}, {8{PStrb[1]}}, {8{PStrb[0]}}};
        Merged   = (RegValue & ~ByteMask) | (PWData[20:0] & ByteMask);
    end

    // Marks the write data bits above the widest register as unused.
    always_comb
    begin
        unused_bits = ^{PStrb[3], PWData[31:21]};
    end

    // Registers the response without reset so that the first transfer after reset is answered.
    always_ff @(posedge PClk)
    begin
        PRData  <= RDataNext;
        PSlvErr <= SlvErrNext;
    end

    // Holds the software registers and applies a write at the end of its access phase.
    always_ff @(posedge PClk or negedge PRst)
    begin
        if (!PRst)
        begin
            Start         <= 1'b0;
            SlowRef       <= 1'b0;
            Timing.TInit1 <= 21'd80000;
            Timing.TInit3 <= 21'd1600000;
            Timing.TInit4 <= 21'd800;
            Timing.TXpr   <= 9'd119;
            Timing.TMrw   <= 5'd2;
            Timing.TMrd   <= 5'd7;
            Timing.TZqCal <= 9'd401;
            Timing.TZqLat <= 5'd13;
            Timing.TDllk  <= 9'd257;
            Timing.TRcd   <= 6'd7;
            Timing.TRc    <= 6'd20;
            Timing.TRdA   <= 6'd10;
            Timing.TWrA   <= 6'd27;
            Timing.TWtrL  <= 6'd12;
            Timing.TWtrS  <= 6'd9;
            Timing.TRfc1  <= 9'd118;
            Timing.TRefi  <= 12'd780;
        end
        else if (WriteEn)
        begin
            // Writes the addressed register.
            case (PAddr)
                ADDR_CTRL:    Start         <= Merged[0];
                ADDR_REFRESH: SlowRef       <= Merged[0];
                ADDR_TINIT1:  Timing.TInit1 <= Merged;
                ADDR_TINIT3:  Timing.TInit3 <= Merged;
                ADDR_TINIT4:  Timing.TInit4 <= Merged;
                ADDR_TXPR:    Timing.TXpr   <= Merged[8:0];
                ADDR_TMRW:    Timing.TMrw   <= Merged[4:0];
                ADDR_TMRD:    Timing.TMrd   <= Merged[4:0];
                ADDR_TZQCAL:  Timing.TZqCal <= Merged[8:0];
                ADDR_TZQLAT:  Timing.TZqLat <= Merged[4:0];
                ADDR_TDLLK:   Timing.TDllk  <= Merged[8:0];
                ADDR_TRCD:    Timing.TRcd   <= Merged[5:0];
                ADDR_TRC:     Timing.TRc    <= Merged[5:0];
                ADDR_TRDA:    Timing.TRdA   <= Merged[5:0];
                ADDR_TWRA:    Timing.TWrA   <= Merged[5:0];
                ADDR_TWTRL:   Timing.TWtrL  <= Merged[5:0];
                ADDR_TWTRS:   Timing.TWtrS  <= Merged[5:0];
                ADDR_TRFC1:   Timing.TRfc1  <= Merged[8:0];
                ADDR_TREFI:   Timing.TRefi  <= Merged[11:0];
                default:      ;
            endcase
        end
    end

endmodule

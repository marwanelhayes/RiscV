import ddr5_pkg::*;

// Instantiated in ddr5_ctrl.
module ddr5_axi
#(
    parameter int DATA_WIDTH = 64,
    parameter int ID_WIDTH   = 4
)
(
    input  logic                    clk,
    input  logic                    AxiRst,

    input  logic [ID_WIDTH-1:0]     AWId,
    input  logic [31:0]             AWAddr,
    input  logic [7:0]              AWLen,
    input  logic [2:0]              AWSize,
    input  logic [1:0]              AWBurst,
    input  logic                    AWValid,
    output logic                    AWReady,

    input  logic [DATA_WIDTH-1:0]   WData,
    input  logic [DATA_WIDTH/8-1:0] WStrb,
    input  logic                    WLast,
    input  logic                    WValid,
    output logic                    WReady,

    output logic [ID_WIDTH-1:0]     BId,
    output logic [1:0]              BResp,
    output logic                    BValid,
    input  logic                    BReady,

    input  logic [ID_WIDTH-1:0]     ARId,
    input  logic [31:0]             ARAddr,
    input  logic [7:0]              ARLen,
    input  logic [2:0]              ARSize,
    input  logic [1:0]              ARBurst,
    input  logic                    ARValid,
    output logic                    ARReady,

    output logic [ID_WIDTH-1:0]     RId,
    output logic [DATA_WIDTH-1:0]   RData,
    output logic [1:0]              RResp,
    output logic                    RLast,
    output logic                    RValid,
    input  logic                    RReady,

    input  logic                    Open,
    output logic                    OpenAck,

    input  logic                    ReqFull,
    output logic                    ReqWrEn,
    output req_t                    ReqData,

    input  logic                    RspEmpty,
    output logic                    RspRdEn,
    input  logic [255:0]            RspData
);

    localparam int BYTES  = DATA_WIDTH / 8;
    localparam int WORDS  = 256 / DATA_WIDTH;
    localparam int LANE_W = $clog2(BYTES);
    localparam int BIT_W  = $clog2(DATA_WIDTH);
    localparam int WORD_W = $clog2(WORDS);

    logic              Alive;

    logic              AWFire;
    logic              WFire;
    logic              BFire;
    logic              AWRefused;
    logic              WrBusy;
    logic              WDone;
    logic              WrRefused;
    logic [30:0]       WAddr;
    logic [1:0]        WSize;
    logic [11:0]       WMask;
    logic [11:0]       WNext;
    logic [WORD_W-1:0] WWord;
    logic              WClose;
    logic              BlkSend;
    logic [25:0]       BlkAddr;
    logic [31:0]       BlkStrb;
    logic [255:0]      BlkData;

    logic              ARFire;
    logic              RFire;
    logic              ARRefused;
    logic              RdBusy;
    logic              RdRefused;
    logic [11:0]       RAddr;
    logic [1:0]        RSize;
    logic [11:0]       RMask;
    logic [11:0]       RNext;
    logic [WORD_W-1:0] RWord;
    logic [7:0]        RBeats;

    logic              QNeed;
    logic [30:0]       QAddr;
    logic [11:0]       QNext;
    logic [7:0]        QBeats;
    logic              QStep;
    logic [2:0]        Outstanding;

    logic              RdWait;
    logic              GrantRd;
    logic              LastWasRd;
    logic              WrSent;
    logic              RdSent;
    logic              unused_bits;

    // Gives the address bits that change from beat to beat for a burst type.
    function automatic logic [11:0] burst_mask(input logic [7:0] FnLen, input logic [1:0] FnSize, input logic [1:0] FnBurst);
        // Selects no bits for FIXED, all bits for INCR and the wrap window for WRAP.
        case (FnBurst)
            2'b01:   burst_mask = 12'hFFF;
            2'b10:   burst_mask = (12'(FnLen) << FnSize) | ~(12'hFFF << FnSize);
            default: burst_mask = 12'h000;
        endcase
    endfunction

    // Gives the page offset of the beat that follows.
    function automatic logic [11:0] next_offset(input logic [11:0] FnAddr, input logic [1:0] FnSize, input logic [11:0] FnMask);
        logic [11:0] Inc;
        Inc         = (FnAddr & (12'hFFF << FnSize)) + (12'd1 << FnSize);
        next_offset = (FnAddr & ~FnMask) | (Inc & FnMask);
    endfunction

    ddr5_sync #(.WIDTH(1)) OpenSync
    (
        .Clk(clk),
        .Rst(AxiRst),
        .In(Open),
        .Out(OpenAck)
    );

    // Marks the address bit above the device as unused.
    always_comb
    begin
        unused_bits = AWAddr[31] ^ ARAddr[31];
    end

    // Drives the write channels and finds the end of the collected block.
    always_comb
    begin
        AWReady   = Alive && !WrBusy;
        WReady    = WrBusy && !WDone && !BlkSend;
        BValid    = WrBusy && WDone && !BlkSend;
        BResp     = {WrRefused, 1'b0};
        AWFire    = AWValid && AWReady;
        WFire     = WValid && WReady;
        BFire     = BValid && BReady;
        AWRefused = !OpenAck || (AWBurst == 2'b11) || (AWSize > 3'(LANE_W));
        WWord     = WAddr[4:LANE_W];
        WNext     = next_offset(WAddr[11:0], WSize, WMask);
        WClose    = WFire && (WLast || (WNext[11:5] != WAddr[11:5]));
    end

    // Drives the read channels and takes a response word at its last beat.
    always_comb
    begin
        ARReady   = Alive && !RdBusy;
        RValid    = RdBusy && (RdRefused || !RspEmpty);
        RResp     = {RdRefused, 1'b0};
        RLast     = RBeats == 8'd0;
        ARFire    = ARValid && ARReady;
        RFire     = RValid && RReady;
        ARRefused = !OpenAck || (ARBurst == 2'b11) || (ARSize > 3'(LANE_W));
        RWord     = RAddr[4:LANE_W];
        RNext     = next_offset(RAddr, RSize, RMask);
        RspRdEn   = RFire && !RdRefused && (RLast || (RNext[11:5] != RAddr[11:5]));
        RData     = '0;
        if (!RspEmpty)
        begin
            RData = RspData[{RWord, {BIT_W{1'b0}}} +: DATA_WIDTH];
        end
    end

    // Serves waiting read and write requests in turn and walks the request address.
    always_comb
    begin
        RdWait  = QNeed && (Outstanding < 3'd4);
        GrantRd = RdWait && !(BlkSend && LastWasRd);
        ReqWrEn = (RdWait || BlkSend) && !ReqFull;
        WrSent  = ReqWrEn && !GrantRd;
        RdSent  = ReqWrEn && GrantRd;
        QStep   = RdSent || !QNeed;
        QNext   = next_offset(QAddr[11:0], RSize, RMask);
        ReqData = '0;
        if (GrantRd)
        begin
            ReqData.Block = QAddr[30:5];
        end
        else
        begin
            ReqData.Write = 1'b1;
            ReqData.Block = BlkAddr;
            ReqData.Strb  = BlkStrb;
            ReqData.Data  = BlkData;
        end
    end

    // Holds the progress of the write transaction.
    always_ff @(posedge clk or negedge AxiRst)
    begin
        if (!AxiRst)
        begin
            Alive   <= 1'b0;
            WrBusy  <= 1'b0;
            WDone   <= 1'b0;
            BlkSend <= 1'b0;
        end
        else
        begin
            Alive <= 1'b1;
            if (AWFire)
            begin
                WrBusy <= 1'b1;
                WDone  <= 1'b0;
            end
            if (BFire)
            begin
                WrBusy <= 1'b0;
            end
            if (WFire && WLast)
            begin
                WDone <= 1'b1;
            end
            if (WrSent)
            begin
                BlkSend <= 1'b0;
            end
            if (WClose && !WrRefused && ((|BlkStrb) || (|WStrb)))
            begin
                BlkSend <= 1'b1;
            end
        end
    end

    // Holds the write address information and collects the bytes of one block.
    always_ff @(posedge clk)
    begin
        if (AWFire)
        begin
            BId       <= AWId;
            WrRefused <= AWRefused;
            WAddr     <= AWAddr[30:0];
            WSize     <= AWSize[1:0];
            WMask     <= burst_mask(AWLen, AWSize[1:0], AWBurst);
        end
        if (AWFire || WrSent)
        begin
            BlkStrb <= '0;
        end
        if (WFire)
        begin
            WAddr[11:0] <= WNext;
            BlkAddr     <= WAddr[30:5];
            for (int unsigned i = 0; i < WORDS; i++)
            begin
                for (int unsigned b = 0; b < BYTES; b++)
                begin
                    if ((WWord == WORD_W'(i)) && WStrb[LANE_W'(b)])
                    begin
                        BlkData[8'(i * DATA_WIDTH + 8 * b) +: 8] <= WData[BIT_W'(8 * b) +: 8];
                        BlkStrb[5'(i * BYTES + b)]               <= 1'b1;
                    end
                end
            end
        end
    end

    // Holds the progress of the read transaction, its requests and the read credits.
    always_ff @(posedge clk or negedge AxiRst)
    begin
        if (!AxiRst)
        begin
            RdBusy      <= 1'b0;
            QNeed       <= 1'b0;
            QBeats      <= '0;
            Outstanding <= '0;
            LastWasRd   <= 1'b0;
        end
        else
        begin
            Outstanding <= Outstanding + 3'(RdSent) - 3'(RspRdEn);
            if (ReqWrEn)
            begin
                LastWasRd <= GrantRd;
            end
            if (RFire && RLast)
            begin
                RdBusy <= 1'b0;
            end
            if (ARFire)
            begin
                RdBusy <= 1'b1;
                QNeed  <= !ARRefused;
                QBeats <= ARLen;
                if (ARRefused)
                begin
                    QBeats <= '0;
                end
            end
            else if (QStep)
            begin
                QNeed <= (QBeats != 8'd0) && (QNext[11:5] != QAddr[11:5]);
                if (QBeats != 8'd0)
                begin
                    QBeats <= QBeats - 8'd1;
                end
            end
        end
    end

    // Holds the read address information and advances the data and request addresses.
    always_ff @(posedge clk)
    begin
        if (ARFire)
        begin
            RId       <= ARId;
            RdRefused <= ARRefused;
            RAddr     <= ARAddr[11:0];
            QAddr     <= ARAddr[30:0];
            RSize     <= ARSize[1:0];
            RMask     <= burst_mask(ARLen, ARSize[1:0], ARBurst);
            RBeats    <= ARLen;
        end
        else
        begin
            if (RFire)
            begin
                RAddr  <= RNext;
                RBeats <= RBeats - 8'd1;
            end
            if (QStep && (QBeats != 8'd0))
            begin
                QAddr[11:0] <= QNext;
            end
        end
    end

endmodule

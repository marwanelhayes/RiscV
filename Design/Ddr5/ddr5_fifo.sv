// Instantiated in ddr5_ctrl.
module ddr5_fifo
#(
    parameter int WIDTH = 8,
    parameter int DEPTH = 4
)
(
    input  logic             WrClk,
    input  logic             WrRst,
    input  logic             WrEn,
    input  logic [WIDTH-1:0] WrData,
    output logic             Full,

    input  logic             RdClk,
    input  logic             RdRst,
    input  logic             RdEn,
    output logic [WIDTH-1:0] RdData,
    output logic             Empty
);

    localparam int IDX_W = $clog2(DEPTH);
    localparam int PTR_W = IDX_W + 1;
    localparam logic [PTR_W-1:0] FULL_MASK = PTR_W'(3) << (PTR_W - 2);

    logic [WIDTH-1:0] Mem [DEPTH];

    logic             WrTake;
    logic [PTR_W-1:0] WrBin;
    logic [PTR_W-1:0] WrBinNext;
    logic [PTR_W-1:0] WrGray;
    logic [PTR_W-1:0] WrGraySync;

    logic             RdTake;
    logic [PTR_W-1:0] RdBin;
    logic [PTR_W-1:0] RdBinNext;
    logic [PTR_W-1:0] RdGray;
    logic [PTR_W-1:0] RdGraySync;

    ddr5_sync #(.WIDTH(PTR_W)) WrPtrSync
    (
        .Clk(RdClk),
        .Rst(RdRst),
        .In(WrGray),
        .Out(WrGraySync)
    );

    ddr5_sync #(.WIDTH(PTR_W)) RdPtrSync
    (
        .Clk(WrClk),
        .Rst(WrRst),
        .In(RdGray),
        .Out(RdGraySync)
    );

    // Flags a full queue from the write pointer and the synchronized read pointer.
    always_comb
    begin
        Full = (WrGray ^ RdGraySync) == FULL_MASK;
    end

    // Flags an empty queue from the read pointer and the synchronized write pointer.
    always_comb
    begin
        Empty = RdGray == WrGraySync;
    end

    // Advances the write pointer on an accepted write.
    always_comb
    begin
        WrTake    = WrEn && !Full;
        WrBinNext = WrBin + PTR_W'(WrTake);
    end

    // Advances the read pointer on an accepted read.
    always_comb
    begin
        RdTake    = RdEn && !Empty;
        RdBinNext = RdBin + PTR_W'(RdTake);
    end

    // Reads the head word.
    always_comb
    begin
        RdData = Mem[RdBin[IDX_W-1:0]];
    end

    // Registers the write pointer in binary and Gray code.
    always_ff @(posedge WrClk or negedge WrRst)
    begin
        if (!WrRst)
        begin
            WrBin  <= '0;
            WrGray <= '0;
        end
        else
        begin
            WrBin  <= WrBinNext;
            WrGray <= WrBinNext ^ (WrBinNext >> 1);
        end
    end

    // Registers the read pointer in binary and Gray code.
    always_ff @(posedge RdClk or negedge RdRst)
    begin
        if (!RdRst)
        begin
            RdBin  <= '0;
            RdGray <= '0;
        end
        else
        begin
            RdBin  <= RdBinNext;
            RdGray <= RdBinNext ^ (RdBinNext >> 1);
        end
    end

    // Stores an accepted word.
    always_ff @(posedge WrClk)
    begin
        if (WrTake)
        begin
            Mem[WrBin[IDX_W-1:0]] <= WrData;
        end
    end

endmodule

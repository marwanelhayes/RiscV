// Instantiated in ddr5_ctrl.
module ddr5_refresh
(
    input  logic        DfiClk,
    input  logic        DfiRst,

    input  logic        SlowRef,
    input  logic [11:0] TRefi,
    input  logic        FirstRef,
    input  logic        RefSent,
    output logic        RefPending
);

    logic        SlowSynced;
    logic        Running;
    logic [12:0] Count;
    logic [12:0] LastCount;
    logic        IntervalEnd;

    ddr5_sync #(.WIDTH(1)) SlowRefSync
    (
        .Clk(DfiClk),
        .Rst(DfiRst),
        .In(SlowRef),
        .Out(SlowSynced)
    );

    // Finds the end of the interval at the present refresh rate.
    always_comb
    begin
        LastCount = 13'(TRefi) - 13'd1;
        if (SlowSynced)
        begin
            LastCount = {TRefi, 1'b0} - 13'd1;
        end
        IntervalEnd = Running && (Count >= LastCount);
    end

    // Counts the intervals from the first refresh and holds a due refresh until it is sent.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            Running    <= 1'b0;
            Count      <= '0;
            RefPending <= 1'b0;
        end
        else
        begin
            if (FirstRef)
            begin
                Running <= 1'b1;
            end
            if (IntervalEnd)
            begin
                Count <= '0;
            end
            else if (Running)
            begin
                Count <= Count + 13'd1;
            end
            if (IntervalEnd)
            begin
                RefPending <= 1'b1;
            end
            else if (RefSent)
            begin
                RefPending <= 1'b0;
            end
        end
    end

endmodule

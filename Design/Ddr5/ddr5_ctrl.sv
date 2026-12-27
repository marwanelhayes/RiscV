import ddr5_pkg::*;

// Instantiated in ddr5_top as Dut.
module ddr5_ctrl
#(
    parameter int DATA_WIDTH = 64,
    parameter int ID_WIDTH   = 4
)
(
    input  logic                    clk,
    input  logic                    PClk,
    input  logic                    DfiClk,
    input  logic                    rst,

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

    input  logic                    PSel,
    input  logic                    PEnable,
    input  logic                    PWrite,
    input  logic [11:0]             PAddr,
    input  logic [31:0]             PWData,
    input  logic [3:0]              PStrb,
    output logic [31:0]             PRData,
    output logic                    PReady,
    output logic                    PSlvErr,

    output logic                    DfiResetN,
    output logic [3:0]              DfiCsN,
    output logic [3:0][13:0]        DfiCa,
    output logic                    DfiWrEn,
    output logic [127:0]            DfiWrData,
    output logic [15:0]             DfiWrMask,
    input  logic                    DfiRdValid,
    input  logic [127:0]            DfiRdData,
    output logic                    TrainReq,
    output logic                    TrainStage,
    input  logic                    TrainDone
);

    logic         AxiRst;
    logic         PRst;
    logic         DfiRst;

    timing_t      Timing;
    logic         Start;
    logic         SlowRef;
    logic [3:0]   StateGray;
    logic         Open;
    logic         OpenAck;

    cmd_t         InitCmd;
    logic         DevResetN;
    logic         DevCsLow;
    logic         FirstRef;
    logic         RefPending;
    logic         RefSent;
    cmd_t         SchedCmd;
    logic [255:0] SchedData;
    logic [31:0]  SchedStrb;

    logic         ReqFull;
    logic         ReqWrEn;
    req_t         ReqWrData;
    logic         ReqEmpty;
    logic         ReqRdEn;
    req_t         ReqRdData;

    logic         RspFull;
    logic         RspWrEn;
    logic [255:0] RspWrData;
    logic         RspEmpty;
    logic         RspRdEn;
    logic [255:0] RspRdData;
    logic         unused_bits;

    // Marks the full flag that the read credits make unnecessary as unused.
    always_comb
    begin
        unused_bits = RspFull;
    end

    ddr5_sync #(.WIDTH(1)) AxiRstSync
    (
        .Clk(clk),
        .Rst(rst),
        .In(1'b1),
        .Out(AxiRst)
    );

    ddr5_sync #(.WIDTH(1)) PRstSync
    (
        .Clk(PClk),
        .Rst(rst),
        .In(1'b1),
        .Out(PRst)
    );

    ddr5_sync #(.WIDTH(1)) DfiRstSync
    (
        .Clk(DfiClk),
        .Rst(rst),
        .In(1'b1),
        .Out(DfiRst)
    );

    ddr5_regs Regs
    (
        .PClk(PClk),
        .PRst(PRst),
        .PSel(PSel),
        .PEnable(PEnable),
        .PWrite(PWrite),
        .PAddr(PAddr),
        .PWData(PWData),
        .PStrb(PStrb),
        .PRData(PRData),
        .PReady(PReady),
        .PSlvErr(PSlvErr),
        .Timing(Timing),
        .Start(Start),
        .SlowRef(SlowRef),
        .StateGray(StateGray)
    );

    ddr5_init Init
    (
        .DfiClk(DfiClk),
        .DfiRst(DfiRst),
        .Start(Start),
        .OpenAck(OpenAck),
        .Timing(Timing),
        .InitCmd(InitCmd),
        .DevResetN(DevResetN),
        .DevCsLow(DevCsLow),
        .TrainReq(TrainReq),
        .TrainStage(TrainStage),
        .TrainDone(TrainDone),
        .FirstRef(FirstRef),
        .Open(Open),
        .StateGray(StateGray)
    );

    ddr5_refresh Refresh
    (
        .DfiClk(DfiClk),
        .DfiRst(DfiRst),
        .SlowRef(SlowRef),
        .TRefi(Timing.TRefi),
        .FirstRef(FirstRef),
        .RefSent(RefSent),
        .RefPending(RefPending)
    );

    ddr5_sched Sched
    (
        .DfiClk(DfiClk),
        .DfiRst(DfiRst),
        .Open(Open),
        .Timing(Timing),
        .ReqEmpty(ReqEmpty),
        .ReqData(ReqRdData),
        .ReqRdEn(ReqRdEn),
        .RefPending(RefPending),
        .RefSent(RefSent),
        .SchedCmd(SchedCmd),
        .SchedData(SchedData),
        .SchedStrb(SchedStrb)
    );

    ddr5_dfi Dfi
    (
        .DfiClk(DfiClk),
        .DfiRst(DfiRst),
        .InitCmd(InitCmd),
        .SchedCmd(SchedCmd),
        .DevResetN(DevResetN),
        .DevCsLow(DevCsLow),
        .SchedData(SchedData),
        .SchedStrb(SchedStrb),
        .DfiResetN(DfiResetN),
        .DfiCsN(DfiCsN),
        .DfiCa(DfiCa),
        .DfiWrEn(DfiWrEn),
        .DfiWrData(DfiWrData),
        .DfiWrMask(DfiWrMask),
        .DfiRdValid(DfiRdValid),
        .DfiRdData(DfiRdData),
        .RspWrEn(RspWrEn),
        .RspData(RspWrData)
    );

    ddr5_axi #(.DATA_WIDTH(DATA_WIDTH), .ID_WIDTH(ID_WIDTH)) Axi
    (
        .clk(clk),
        .AxiRst(AxiRst),
        .AWId(AWId),
        .AWAddr(AWAddr),
        .AWLen(AWLen),
        .AWSize(AWSize),
        .AWBurst(AWBurst),
        .AWValid(AWValid),
        .AWReady(AWReady),
        .WData(WData),
        .WStrb(WStrb),
        .WLast(WLast),
        .WValid(WValid),
        .WReady(WReady),
        .BId(BId),
        .BResp(BResp),
        .BValid(BValid),
        .BReady(BReady),
        .ARId(ARId),
        .ARAddr(ARAddr),
        .ARLen(ARLen),
        .ARSize(ARSize),
        .ARBurst(ARBurst),
        .ARValid(ARValid),
        .ARReady(ARReady),
        .RId(RId),
        .RData(RData),
        .RResp(RResp),
        .RLast(RLast),
        .RValid(RValid),
        .RReady(RReady),
        .Open(Open),
        .OpenAck(OpenAck),
        .ReqFull(ReqFull),
        .ReqWrEn(ReqWrEn),
        .ReqData(ReqWrData),
        .RspEmpty(RspEmpty),
        .RspRdEn(RspRdEn),
        .RspData(RspRdData)
    );

    ddr5_fifo #(.WIDTH(315), .DEPTH(4)) ReqFifo
    (
        .WrClk(clk),
        .WrRst(AxiRst),
        .WrEn(ReqWrEn),
        .WrData(ReqWrData),
        .Full(ReqFull),
        .RdClk(DfiClk),
        .RdRst(DfiRst),
        .RdEn(ReqRdEn),
        .RdData(ReqRdData),
        .Empty(ReqEmpty)
    );

    ddr5_fifo #(.WIDTH(256), .DEPTH(4)) RspFifo
    (
        .WrClk(DfiClk),
        .WrRst(DfiRst),
        .WrEn(RspWrEn),
        .WrData(RspWrData),
        .Full(RspFull),
        .RdClk(clk),
        .RdRst(AxiRst),
        .RdEn(RspRdEn),
        .RdData(RspRdData),
        .Empty(RspEmpty)
    );

endmodule

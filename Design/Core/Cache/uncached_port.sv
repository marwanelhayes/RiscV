import shared_pkg::*;

// Instantiated in memory_stage as UcPort.
module uncached_port
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4
)
(
    input  logic                      clk,
    input  logic                      rst,

    input  logic                      Req,
    input  logic                      IsWrite,
    input  logic [ADDR_WIDTH-1:0]     Addr,
    input  logic [2:0]                Size,
    input  logic [DATA_WIDTH-1:0]     WData,
    input  logic [(DATA_WIDTH/8)-1:0] ByteEn,
    input  logic                      StallW,

    output logic                      Busy,
    output logic                      Done,
    output logic [DATA_WIDTH-1:0]     RData,
    output logic                      Err,

    output logic [ADDR_WIDTH-1:0]     MAWAddr,
    output logic [7:0]                MAWLen,
    output logic [AXI_SIZE-1:0]       MAWSize,
    output axi_burst_t                MAWBurst,
    output logic                      MAWValid,
    input  logic                      MAWReady,

    output logic [DATA_WIDTH-1:0]     MWData,
    output logic [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                      MWLast,
    output logic                      MWValid,
    input  logic                      MWReady,

    output logic                      MBReady,
    input  axi_resp_t                 MBResp,
    input  logic                      MBValid,

    output logic [ADDR_WIDTH-1:0]     MARAddr,
    output logic [7:0]                MARLen,
    output logic [AXI_SIZE-1:0]       MARSize,
    output axi_burst_t                MARBurst,
    output logic                      MARValid,
    input  logic                      MARReady,

    output logic                      MRReady,
    input  logic [DATA_WIDTH-1:0]     MRRData,
    input  axi_resp_t                 MRRResp,
    input  logic                      MRRLast,
    input  logic                      MRRValid
);

    typedef enum logic [1:0] {UcIdle, UcAddr, UcResp, UcDone} uc_state_t;

    uc_state_t State;
    logic                      WriteQ;
    logic [ADDR_WIDTH-1:0]     AddrQ;
    logic [2:0]                SizeQ;
    logic [DATA_WIDTH-1:0]     WDataQ;
    logic [(DATA_WIDTH/8)-1:0] ByteEnQ;
    logic                      ArPend;
    logic                      AwPend;
    logic                      WPend;
    logic                      AddrLeft;
    logic                      RespHandshake;
    logic                      RespErr;
    logic                      unused_rlast;

    // Consumes MRRLast, which is unused because every uncached read is a single beat.
    always_comb
    begin
        unused_rlast = MRRLast;
    end

    // Computes the outstanding-address flag and the response handshake and error for a read or a write.
    always_comb
    begin
        AddrLeft = (ArPend && !MARReady) || (AwPend && !MAWReady) || (WPend && !MWReady);
        if (WriteQ)
        begin
            RespHandshake = MBValid && MBReady;
            RespErr       = (MBResp != AXI_OKAY);
        end
        else
        begin
            RespHandshake = MRRValid && MRReady;
            RespErr       = (MRRResp != AXI_OKAY);
        end
    end

    // Drives the AXI master channels and the busy and done status from the latched request.
    always_comb
    begin
        Busy     = (State != UcIdle);
        Done     = (State == UcDone);

        MARAddr  = AddrQ;
        MARLen   = 8'd0;
        MARSize  = AXI_SIZE'(SizeQ);
        MARBurst = INCR;
        MARValid = ArPend;
        MRReady  = (State == UcResp) && !WriteQ;

        MAWAddr  = AddrQ;
        MAWLen   = 8'd0;
        MAWSize  = AXI_SIZE'(SizeQ);
        MAWBurst = INCR;
        MAWValid = AwPend;
        MWData   = WDataQ;
        MWStrb   = ByteEnQ;
        MWLast   = 1'b1;
        MWValid  = WPend;
        MBReady  = (State == UcResp) && WriteQ;
    end

    // Registers the FSM state, the channel valid flags and the error flag.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State <= UcIdle;
            WriteQ <= 1'b0;
            ArPend <= 1'b0;
            AwPend <= 1'b0;
            WPend <= 1'b0;
            Err <= 1'b0;
        end
        else
        begin
            // Steps the uncached access FSM from request through address and response phases to done.
            case (State)
                UcIdle:
                begin
                    if (Req)
                    begin
                        State <= UcAddr;
                        WriteQ <= IsWrite;
                        ArPend <= !IsWrite;
                        AwPend <= IsWrite;
                        WPend <= IsWrite;
                    end
                end
                UcAddr:
                begin
                    if (MARReady)
                        ArPend <= 1'b0;
                    if (MAWReady)
                        AwPend <= 1'b0;
                    if (MWReady)
                        WPend <= 1'b0;
                    if (!AddrLeft)
                        State <= UcResp;
                end
                UcResp:
                begin
                    if (RespHandshake)
                    begin
                        State <= UcDone;
                        Err <= RespErr;
                    end
                end
                UcDone:
                begin
                    if (!StallW)
                    begin
                        State <= UcIdle;
                        Err <= 1'b0;
                    end
                end
                default: State <= UcIdle;
            endcase
        end
    end

    // Latches the request payload without reset, which is read only behind State.
    always_ff @(posedge clk)
    begin
        if ((State == UcIdle) && Req)
        begin
            AddrQ <= Addr;
            SizeQ <= Size;
            WDataQ <= WData;
            ByteEnQ <= ByteEn;
        end

        if ((State == UcResp) && RespHandshake)
            RData <= MRRData;
    end

endmodule

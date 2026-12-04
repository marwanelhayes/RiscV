// =============================================================================
// uncached_port.sv
// -----------------------------------------------------------------------------
// Single-beat AXI4 master for accesses to non-cacheable (I/O) addresses
// (Priv §3.6: I/O regions are neither cached nor merged).
//
// Responsibilities:
//   - Issue exactly one AXI beat per access: exact address, AxSIZE = access
//     size, AxLEN = 0, INCR, WSTRB = byte enables (AMBA AXI4 A3.4.1)
//   - Store: AW and W issued together, each VALID drops on its own handshake
//   - Register the read data and the bus error (resp != OKAY) once, so the
//     error is a register and the pipeline never sees a combinational path
//   - Hold Done until the M instruction advances (!StallW): the access is
//     never reissued during a pipeline freeze
// =============================================================================
import shared_pkg::*;

module uncached_port
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4 // AxSIZE port width (as the cache)
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                            clk,
    input  logic                            rst,     // active low, asynchronous

    // ─── Request from memory_stage ────────────────────────────────────────────
    input  logic                            Req,     // uncached access in M, not yet started
    input  logic                            IsWrite, // store (else load)
    input  logic       [ADDR_WIDTH-1:0]     Addr,    // exact physical address
    input  logic       [2:0]                Size,    // log2(bytes)
    input  logic       [DATA_WIDTH-1:0]     WData,   // store data, replicated over the lanes
    input  logic       [(DATA_WIDTH/8)-1:0] ByteEn,  // store byte enables
    input  logic                            StallW,  // M instruction is held

    // ─── Response to memory_stage ─────────────────────────────────────────────
    output logic                            Busy,    // port owns the AXI master
    output logic                            Done,    // access complete, held until !StallW
    output logic       [DATA_WIDTH-1:0]     RData,   // load data, byte lanes as on the bus
    output logic                            Err,     // bus answered with an error

    // ─── AXI4 master: write address channel ───────────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     MAWAddr,
    output logic       [7:0]                MAWLen,
    output logic       [AXI_SIZE-1:0]       MAWSize,
    output axi_burst_t                      MAWBurst,
    output logic                            MAWValid,
    input  logic                            MAWReady,

    // ─── AXI4 master: write data channel ──────────────────────────────────────
    output logic       [DATA_WIDTH-1:0]     MWData,
    output logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                            MWLast,
    output logic                            MWValid,
    input  logic                            MWReady,

    // ─── AXI4 master: write response channel ──────────────────────────────────
    output logic                            MBReady,
    input  axi_resp_t                       MBResp,
    input  logic                            MBValid,

    // ─── AXI4 master: read address channel ────────────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     MARAddr,
    output logic       [7:0]                MARLen,
    output logic       [AXI_SIZE-1:0]       MARSize,
    output axi_burst_t                      MARBurst,
    output logic                            MARValid,
    input  logic                            MARReady,

    // ─── AXI4 master: read data channel ───────────────────────────────────────
    output logic                            MRReady,
    input  logic       [DATA_WIDTH-1:0]     MRRData,
    input  axi_resp_t                       MRRResp,
    input  logic                            MRRLast,
    input  logic                            MRRValid
);

    typedef enum logic [1:0] {UcIdle, UcAddr, UcResp, UcDone} uc_state_t;

    uc_state_t State;
    logic                      WriteQ;              // latched request
    logic [ADDR_WIDTH-1:0]     AddrQ;
    logic [2:0]                SizeQ;
    logic [DATA_WIDTH-1:0]     WDataQ;
    logic [(DATA_WIDTH/8)-1:0] ByteEnQ;
    logic                      ArPend;              // AR VALID
    logic                      AwPend;              // AW VALID
    logic                      WPend;               // W VALID
    logic                      AddrLeft;            // an address/data beat still waits
    logic                      RespHandshake;       // R or B accepted
    logic                      RespErr;
    logic                      unused_rlast;

    always_comb
    begin
        unused_rlast = MRRLast;                     // AxLEN = 0: the only beat is the last
    end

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

    // ─── Control: FSM, VALIDs, error ─────────────────────────────────────────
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

    // ─── Payload: no reset, read only behind State ───────────────────────────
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

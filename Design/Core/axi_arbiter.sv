import shared_pkg::*;

// Instantiated in riscv_processor as Arbiter.
module axi_arbiter
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4
)
(
    input  logic                      clk,
    input  logic                      rst,

    input  logic [ADDR_WIDTH-1:0]     IMARAddr,
    input  logic [7:0]                IMARLen,
    input  logic [AXI_SIZE-1:0]       IMARSize,
    input  axi_burst_t                IMARBurst,
    input  logic                      IMARValid,
    output logic                      IMARReady,
    input  logic                      IMRReady,
    output logic [DATA_WIDTH-1:0]     IMRRData,
    output axi_resp_t                 IMRRResp,
    output logic                      IMRRLast,
    output logic                      IMRRValid,

    input  logic [ADDR_WIDTH-1:0]     DMAWAddr,
    input  logic [7:0]                DMAWLen,
    input  logic [AXI_SIZE-1:0]       DMAWSize,
    input  axi_burst_t                DMAWBurst,
    input  logic                      DMAWValid,
    output logic                      DMAWReady,
    input  logic [DATA_WIDTH-1:0]     DMWData,
    input  logic [(DATA_WIDTH/8)-1:0] DMWStrb,
    input  logic                      DMWLast,
    input  logic                      DMWValid,
    output logic                      DMWReady,
    input  logic                      DMBReady,
    output axi_resp_t                 DMBResp,
    output logic                      DMBValid,
    input  logic [ADDR_WIDTH-1:0]     DMARAddr,
    input  logic [7:0]                DMARLen,
    input  logic [AXI_SIZE-1:0]       DMARSize,
    input  axi_burst_t                DMARBurst,
    input  logic                      DMARValid,
    output logic                      DMARReady,
    input  logic                      DMRReady,
    output logic [DATA_WIDTH-1:0]     DMRRData,
    output axi_resp_t                 DMRRResp,
    output logic                      DMRRLast,
    output logic                      DMRRValid,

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

    typedef enum logic [1:0]
    {
        ArbIdle,
        ArbReadD,
        ArbWriteD,
        ArbReadI
    } arb_state_t;

    arb_state_t State;
    logic       ReadI;
    logic       ReadD;
    logic       WriteD;
    logic       ReadDone;
    logic       WriteDone;

    // Decodes the arbiter state into per-owner read and write strobes and completion flags.
    always_comb
    begin
        ReadI     = (State == ArbReadI);
        ReadD     = (State == ArbReadD);
        WriteD    = (State == ArbWriteD);
        ReadDone  = (ReadI || ReadD) && MRRValid && MRReady && MRRLast;
        WriteDone = WriteD && MBValid && MBReady;
    end

    // Arbitrates one transaction at a time, granting D reads, then D writes, then I reads from idle.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State <= ArbIdle;
        end
        else
        begin
            // Steps idle, read-I, read-D and write-D states on grant and completion.
            case (State)
                ArbIdle:
                begin
                    if (DMARValid)
                    begin
                        State <= ArbReadD;
                    end
                    else if (DMAWValid)
                    begin
                        State <= ArbWriteD;
                    end
                    else if (IMARValid)
                    begin
                        State <= ArbReadI;
                    end
                end
                ArbReadD, ArbReadI:
                begin
                    if (ReadDone)
                    begin
                        State <= ArbIdle;
                    end
                end
                ArbWriteD:
                begin
                    if (WriteDone)
                    begin
                        State <= ArbIdle;
                    end
                end
                default:
                begin
                    State <= ArbIdle;
                end
            endcase
        end
    end

    // Routes the granted reader's read address and data channels to the master port and back.
    always_comb
    begin
        if (ReadI)
        begin
            MARAddr  = IMARAddr;
            MARLen   = IMARLen;
            MARSize  = IMARSize;
            MARBurst = IMARBurst;
        end
        else
        begin
            MARAddr  = DMARAddr;
            MARLen   = DMARLen;
            MARSize  = DMARSize;
            MARBurst = DMARBurst;
        end
        MARValid  = (ReadI && IMARValid) || (ReadD && DMARValid);
        MRReady   = (ReadI && IMRReady) || (ReadD && DMRReady);
        IMARReady = ReadI && MARReady;
        DMARReady = ReadD && MARReady;
        IMRRData  = MRRData;
        IMRRResp  = MRRResp;
        IMRRLast  = MRRLast;
        IMRRValid = ReadI && MRRValid;
        DMRRData  = MRRData;
        DMRRResp  = MRRResp;
        DMRRLast  = MRRLast;
        DMRRValid = ReadD && MRRValid;
    end

    // Routes the D-side write address, data and response channels while D owns a write.
    always_comb
    begin
        MAWAddr   = DMAWAddr;
        MAWLen    = DMAWLen;
        MAWSize   = DMAWSize;
        MAWBurst  = DMAWBurst;
        MAWValid  = WriteD && DMAWValid;
        DMAWReady = WriteD && MAWReady;
        MWData    = DMWData;
        MWStrb    = DMWStrb;
        MWLast    = DMWLast;
        MWValid   = WriteD && DMWValid;
        DMWReady  = WriteD && MWReady;
        MBReady   = WriteD && DMBReady;
        DMBResp   = MBResp;
        DMBValid  = WriteD && MBValid;
    end

endmodule

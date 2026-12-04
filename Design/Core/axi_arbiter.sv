// =============================================================================
// axi_arbiter.sv
// -----------------------------------------------------------------------------
// Merges the I-cache read channels and the D side (D-cache + uncached port)
// into the core's single AXI4 master port. One transaction at a
// time: a read owns the bus from its AR to the R beat with RLAST, a write from
// its AW to its B. D beats I when both wait (the core is blocking: a D request
// comes from a frozen M stage, so I cannot starve).
//
// The grant is registered: a master's VALID is forwarded only from the cycle
// after it was chosen, and the owner cannot change before its transaction
// ends, so a forwarded VALID and its payload stay stable until the handshake
// (AXI4 IHI 0022 A3.2.1). Cost: one cycle per transaction.
//
// Responsibilities:
//   - Choose the next owner in ArbIdle: D read, then D write, then I read
//   - Forward the owner's channels; the other master sees every READY low
//   - Return R beats and B responses to the owner only
//
// ponytail: single transaction, no AXI IDs; add IDs and outstanding
// transactions when a non-blocking cache, an L2 or a DMA master appears.
// =============================================================================
import shared_pkg::*;

module axi_arbiter
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                            clk,
    input  logic                            rst, // active low, asynchronous

    // ─── I side: read channels of the I-cache ─────────────────────────────────
    input  logic       [ADDR_WIDTH-1:0]     IMARAddr,
    input  logic       [7:0]                IMARLen,
    input  logic       [AXI_SIZE-1:0]       IMARSize,
    input  axi_burst_t                      IMARBurst,
    input  logic                            IMARValid,
    output logic                            IMARReady,
    input  logic                            IMRReady,
    output logic       [DATA_WIDTH-1:0]     IMRRData,
    output axi_resp_t                       IMRRResp,
    output logic                            IMRRLast,
    output logic                            IMRRValid,

    // ─── D side: all five channels ────────────────────────────────────────────
    input  logic       [ADDR_WIDTH-1:0]     DMAWAddr,
    input  logic       [7:0]                DMAWLen,
    input  logic       [AXI_SIZE-1:0]       DMAWSize,
    input  axi_burst_t                      DMAWBurst,
    input  logic                            DMAWValid,
    output logic                            DMAWReady,
    input  logic       [DATA_WIDTH-1:0]     DMWData,
    input  logic       [(DATA_WIDTH/8)-1:0] DMWStrb,
    input  logic                            DMWLast,
    input  logic                            DMWValid,
    output logic                            DMWReady,
    input  logic                            DMBReady,
    output axi_resp_t                       DMBResp,
    output logic                            DMBValid,
    input  logic       [ADDR_WIDTH-1:0]     DMARAddr,
    input  logic       [7:0]                DMARLen,
    input  logic       [AXI_SIZE-1:0]       DMARSize,
    input  axi_burst_t                      DMARBurst,
    input  logic                            DMARValid,
    output logic                            DMARReady,
    input  logic                            DMRReady,
    output logic       [DATA_WIDTH-1:0]     DMRRData,
    output axi_resp_t                       DMRRResp,
    output logic                            DMRRLast,
    output logic                            DMRRValid,

    // ─── Core master port ─────────────────────────────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     MAWAddr,
    output logic       [7:0]                MAWLen,
    output logic       [AXI_SIZE-1:0]       MAWSize,
    output axi_burst_t                      MAWBurst,
    output logic                            MAWValid,
    input  logic                            MAWReady,
    output logic       [DATA_WIDTH-1:0]     MWData,
    output logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                            MWLast,
    output logic                            MWValid,
    input  logic                            MWReady,
    output logic                            MBReady,
    input  axi_resp_t                       MBResp,
    input  logic                            MBValid,
    output logic       [ADDR_WIDTH-1:0]     MARAddr,
    output logic       [7:0]                MARLen,
    output logic       [AXI_SIZE-1:0]       MARSize,
    output axi_burst_t                      MARBurst,
    output logic                            MARValid,
    input  logic                            MARReady,
    output logic                            MRReady,
    input  logic       [DATA_WIDTH-1:0]     MRRData,
    input  axi_resp_t                       MRRResp,
    input  logic                            MRRLast,
    input  logic                            MRRValid
);

    typedef enum logic [1:0]
    {
        ArbIdle,
        ArbReadD,
        ArbWriteD,
        ArbReadI
    } arb_state_t;

    // ─── Owner ────────────────────────────────────────────────────────────────
    arb_state_t State;                          // current owner of the bus
    logic ReadI;                                // I owns a read
    logic ReadD;                                // D owns a read
    logic WriteD;                               // D owns a write
    logic ReadDone;                             // R beat with RLAST accepted
    logic WriteDone;                            // B accepted

    always_comb
    begin
        ReadI     = (State == ArbReadI);
        ReadD     = (State == ArbReadD);
        WriteD    = (State == ArbWriteD);
        ReadDone  = (ReadI || ReadD) && MRRValid && MRReady && MRRLast;
        WriteDone = WriteD && MBValid && MBReady;
    end

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State <= ArbIdle;
        end
        else
        begin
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

    // ─── Read address and data: owner's channels only ────────────────────────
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

    // ─── Write channels: D only, while D owns a write ─────────────────────────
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

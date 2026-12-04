// =============================================================================
// axi_decoder.sv
// -----------------------------------------------------------------------------
// AXI4 1-to-N address decoder of the SoC: one slave port (the core's fused bus,
// same port names as risc_data_memory) and three master ports: Dram* (leaves the
// SoC), Rom* (boot ROM) and Apb* (AXI to APB bridge, all I/O devices). An
// address that no region claims is answered inside the decoder with DECERR
// (AXI4 A3.4.4: ARLEN+1 read beats with RLAST, or one write response after the
// last write beat).
//
// Responsibilities:
//   - decode the AR / AW address with the shared_pkg SOC_* constants, in the
//     lookup order of pma.sv: I/O window, then ROM, then DRAM
//   - latch the read target at the AR handshake until RLAST, the write target
//     at the AW handshake until B; route R / B from that target
//   - route W to the AW target; a W beat may precede the AW handshake, in which
//     case it follows the decode of the (held) AW address
//   - hole responder: DECERR beats and DECERR write response
//
// ponytail: one read and one write transaction at a time, no AXI IDs (the core
// issues one transaction at a time); an N x M crossbar replaces this module
// when a second master appears.
// =============================================================================
import shared_pkg::*;

module axi_decoder
#(
    parameter int          DATA_WIDTH = 32,
    parameter int          ADDR_WIDTH = 32,
    parameter int          AXI_SIZE   = 4,
    parameter logic [63:0] IO_BASE    = 64'h0010_0000, // I/O window [IO_BASE, IO_LIMIT)
    parameter logic [63:0] IO_LIMIT   = 64'h1000_1000,
    parameter logic [63:0] ROM_BASE   = 64'h0000_1000,
    parameter int          ROM_LOG2   = 12,
    parameter logic [63:0] DRAM_BASE  = 64'h8000_0000,
    parameter int          DRAM_LOG2  = 26
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                            clk,
    input  logic                            rst, // active low, asynchronous

    // ─── Slave port (core side; names as risc_data_memory) ───────────────────
    input  logic       [ADDR_WIDTH-1:0]     MAWAddr,
    input  logic       [7:0]                MAWLen,
    input  logic       [AXI_SIZE-1:0]       MAWSize,
    input  axi_burst_t                      MAWBurst,
    input  logic                            MAWValid,
    output logic                            MAWReady,
    input  logic       [DATA_WIDTH-1:0]     MWData,
    input  logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                            MWLast,
    input  logic                            MWValid,
    output logic                            MWReady,
    input  logic                            MBReady,
    output axi_resp_t                       MBResp,
    output logic                            MBValid,
    input  logic       [ADDR_WIDTH-1:0]     MARAddr,
    input  logic       [7:0]                MARLen,
    input  logic       [AXI_SIZE-1:0]       MARSize,
    input  axi_burst_t                      MARBurst,
    input  logic                            MARValid,
    output logic                            MARReady,
    input  logic                            MRReady,
    output logic       [DATA_WIDTH-1:0]     MRRData,
    output axi_resp_t                       MRRResp,
    output logic                            MRRLast,
    output logic                            MRRValid,

    // ─── Master port: DRAM (leaves the SoC) ───────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     DramAWAddr,
    output logic       [7:0]                DramAWLen,
    output logic       [AXI_SIZE-1:0]       DramAWSize,
    output axi_burst_t                      DramAWBurst,
    output logic                            DramAWValid,
    input  logic                            DramAWReady,
    output logic       [DATA_WIDTH-1:0]     DramWData,
    output logic       [(DATA_WIDTH/8)-1:0] DramWStrb,
    output logic                            DramWLast,
    output logic                            DramWValid,
    input  logic                            DramWReady,
    output logic                            DramBReady,
    input  axi_resp_t                       DramBResp,
    input  logic                            DramBValid,
    output logic       [ADDR_WIDTH-1:0]     DramARAddr,
    output logic       [7:0]                DramARLen,
    output logic       [AXI_SIZE-1:0]       DramARSize,
    output axi_burst_t                      DramARBurst,
    output logic                            DramARValid,
    input  logic                            DramARReady,
    output logic                            DramRReady,
    input  logic       [DATA_WIDTH-1:0]     DramRData,
    input  axi_resp_t                       DramRResp,
    input  logic                            DramRLast,
    input  logic                            DramRValid,

    // ─── Master port: boot ROM ───────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     RomAWAddr,
    output logic       [7:0]                RomAWLen,
    output logic       [AXI_SIZE-1:0]       RomAWSize,
    output axi_burst_t                      RomAWBurst,
    output logic                            RomAWValid,
    input  logic                            RomAWReady,
    output logic       [DATA_WIDTH-1:0]     RomWData,
    output logic       [(DATA_WIDTH/8)-1:0] RomWStrb,
    output logic                            RomWLast,
    output logic                            RomWValid,
    input  logic                            RomWReady,
    output logic                            RomBReady,
    input  axi_resp_t                       RomBResp,
    input  logic                            RomBValid,
    output logic       [ADDR_WIDTH-1:0]     RomARAddr,
    output logic       [7:0]                RomARLen,
    output logic       [AXI_SIZE-1:0]       RomARSize,
    output axi_burst_t                      RomARBurst,
    output logic                            RomARValid,
    input  logic                            RomARReady,
    output logic                            RomRReady,
    input  logic       [DATA_WIDTH-1:0]     RomRData,
    input  axi_resp_t                       RomRResp,
    input  logic                            RomRLast,
    input  logic                            RomRValid,

    // ─── Master port: AXI to APB bridge ───────────────────────────────
    output logic       [ADDR_WIDTH-1:0]     ApbAWAddr,
    output logic       [7:0]                ApbAWLen,
    output logic       [AXI_SIZE-1:0]       ApbAWSize,
    output axi_burst_t                      ApbAWBurst,
    output logic                            ApbAWValid,
    input  logic                            ApbAWReady,
    output logic       [DATA_WIDTH-1:0]     ApbWData,
    output logic       [(DATA_WIDTH/8)-1:0] ApbWStrb,
    output logic                            ApbWLast,
    output logic                            ApbWValid,
    input  logic                            ApbWReady,
    output logic                            ApbBReady,
    input  axi_resp_t                       ApbBResp,
    input  logic                            ApbBValid,
    output logic       [ADDR_WIDTH-1:0]     ApbARAddr,
    output logic       [7:0]                ApbARLen,
    output logic       [AXI_SIZE-1:0]       ApbARSize,
    output axi_burst_t                      ApbARBurst,
    output logic                            ApbARValid,
    input  logic                            ApbARReady,
    output logic                            ApbRReady,
    input  logic       [DATA_WIDTH-1:0]     ApbRData,
    input  axi_resp_t                       ApbRResp,
    input  logic                            ApbRLast,
    input  logic                            ApbRValid
);

    localparam int NTGT = 3;

    typedef enum logic [1:0] {
        TgtDram = 2'd0,
        TgtRom  = 2'd1,
        TgtApb  = 2'd2,
        TgtErr  = 2'd3             // hole: answered by this module
    } target_t;

    // ─── Address decode ───────────────────────────────────────────────────────
    function automatic target_t decode (input logic [ADDR_WIDTH-1:0] Addr);
        decode = TgtErr;
        if ((Addr >= ADDR_WIDTH'(IO_BASE)) && (Addr < ADDR_WIDTH'(IO_LIMIT)))
            decode = TgtApb;
        else if ((Addr >> ROM_LOG2) == (ADDR_WIDTH'(ROM_BASE) >> ROM_LOG2))
            decode = TgtRom;
        else if ((Addr >> DRAM_LOG2) == (ADDR_WIDTH'(DRAM_BASE) >> DRAM_LOG2))
            decode = TgtDram;
    endfunction:decode

    target_t RdSel;                 // target of the AR address now on the bus
    target_t AwSel;                 // target of the AW address now on the bus
    target_t RdTgt;                 // latched read target (valid while RdBusy)
    target_t WrTgt;                 // latched write target (valid while WrBusy)
    target_t WrSel;                 // target the W channel follows
    logic       WrSelOk;            // W has a target: latched, or AW address present
    logic       RdBusy;             // AR accepted, R not finished
    logic       WrBusy;             // AW accepted, B not finished
    logic       ErrWDone;           // hole write: last W beat taken, DECERR B pending
    logic [7:0] ErrRCnt;            // hole read: beats still to send after this one
    logic       ArHs;
    logic       AwHs;
    logic       RHs;
    logic       BHs;
    logic       ErrWHs;

    // Per-target channel handshake lines (index = target_t value)
    logic [NTGT-1:0]                 ArValidT;
    logic [NTGT-1:0]                 AwValidT;
    logic [NTGT-1:0]                 WValidT;
    logic [NTGT-1:0]                 BReadyT;
    logic [NTGT-1:0]                 RReadyT;
    logic [NTGT-1:0]                 ArReadyT;
    logic [NTGT-1:0]                 AwReadyT;
    logic [NTGT-1:0]                 WReadyT;
    logic [NTGT-1:0]                 BValidT;
    logic [NTGT-1:0]                 RValidT;
    logic [NTGT-1:0]                 RLastT;
    logic [NTGT-1:0][DATA_WIDTH-1:0] RDataT;
    logic [NTGT-1:0][2:0]            RRespT;
    logic [NTGT-1:0][2:0]            BRespT;

    // ─── Target ports ─────────────────────────────────────────────────────────
    always_comb
    begin
        DramAWAddr  = MAWAddr;
        DramAWLen   = MAWLen;
        DramAWSize  = MAWSize;
        DramAWBurst = MAWBurst;
        DramWData   = MWData;
        DramWStrb   = MWStrb;
        DramWLast   = MWLast;
        DramARAddr  = MARAddr;
        DramARLen   = MARLen;
        DramARSize  = MARSize;
        DramARBurst = MARBurst;
        RomAWAddr  = MAWAddr;
        RomAWLen   = MAWLen;
        RomAWSize  = MAWSize;
        RomAWBurst = MAWBurst;
        RomWData   = MWData;
        RomWStrb   = MWStrb;
        RomWLast   = MWLast;
        RomARAddr  = MARAddr;
        RomARLen   = MARLen;
        RomARSize  = MARSize;
        RomARBurst = MARBurst;
        ApbAWAddr  = MAWAddr;
        ApbAWLen   = MAWLen;
        ApbAWSize  = MAWSize;
        ApbAWBurst = MAWBurst;
        ApbWData   = MWData;
        ApbWStrb   = MWStrb;
        ApbWLast   = MWLast;
        ApbARAddr  = MARAddr;
        ApbARLen   = MARLen;
        ApbARSize  = MARSize;
        ApbARBurst = MARBurst;

    end

    always_comb
    begin
        DramARValid = ArValidT[0];
        DramAWValid = AwValidT[0];
        DramWValid  = WValidT[0];
        DramBReady  = BReadyT[0];
        DramRReady  = RReadyT[0];
        RomARValid = ArValidT[1];
        RomAWValid = AwValidT[1];
        RomWValid  = WValidT[1];
        RomBReady  = BReadyT[1];
        RomRReady  = RReadyT[1];
        ApbARValid = ArValidT[2];
        ApbAWValid = AwValidT[2];
        ApbWValid  = WValidT[2];
        ApbBReady  = BReadyT[2];
        ApbRReady  = RReadyT[2];

    end

    always_comb
    begin
        ArReadyT = {ApbARReady, RomARReady, DramARReady};
        AwReadyT = {ApbAWReady, RomAWReady, DramAWReady};
        WReadyT  = {ApbWReady, RomWReady, DramWReady};
        BValidT  = {ApbBValid, RomBValid, DramBValid};
        RValidT  = {ApbRValid, RomRValid, DramRValid};
        RLastT   = {ApbRLast, RomRLast, DramRLast};
        RDataT   = {ApbRData, RomRData, DramRData};
        RRespT   = {ApbRResp, RomRResp, DramRResp};
        BRespT   = {ApbBResp, RomBResp, DramBResp};

    end

    always_comb
    begin
        RdSel = decode(MARAddr);
        AwSel = decode(MAWAddr);
        if (WrBusy)
            WrSel = WrTgt;
        else
            WrSel = AwSel;
        WrSelOk = WrBusy || MAWValid;
    end

    // ─── Read address ─────────────────────────────────────────────────────────
    always_comb
    begin
        MARReady = 1'b0;
        ArValidT = '0;
        if (!RdBusy)
        begin
            if (RdSel == TgtErr)
                MARReady = 1'b1;
            for (int t = 0; t < NTGT; t++)
            begin
                if (RdSel == target_t'(2'(t)))
                begin
                    ArValidT[t] = MARValid;
                    MARReady    = ArReadyT[t];
                end
            end
        end
    end

    // ─── Read data: from the latched target, or the hole responder ───────────
    always_comb
    begin
        MRRData  = '0;
        MRRResp  = AXI_OKAY;
        MRRLast  = 1'b0;
        MRRValid = 1'b0;
        RReadyT  = '0;
        if (RdBusy)
        begin
            if (RdTgt == TgtErr)
            begin
                MRRResp  = AXI_DECERR;
                MRRLast  = (ErrRCnt == 8'd0);
                MRRValid = 1'b1;
            end
            for (int t = 0; t < NTGT; t++)
            begin
                if (RdTgt == target_t'(2'(t)))
                begin
                    MRRData  = RDataT[t];
                    MRRResp  = axi_resp_t'(RRespT[t]);
                    MRRLast  = RLastT[t];
                    MRRValid = RValidT[t];
                    RReadyT[t] = MRReady;
                end
            end
        end
    end

    // ─── Write address ────────────────────────────────────────────────────────
    always_comb
    begin
        MAWReady = 1'b0;
        AwValidT = '0;
        if (!WrBusy)
        begin
            if (AwSel == TgtErr)
                MAWReady = 1'b1;
            for (int t = 0; t < NTGT; t++)
            begin
                if (AwSel == target_t'(2'(t)))
                begin
                    AwValidT[t] = MAWValid;
                    MAWReady    = AwReadyT[t];
                end
            end
        end
    end

    // ─── Write data: follows the AW target ───────────────────────────────────
    always_comb
    begin
        MWReady = 1'b0;
        WValidT = '0;
        if (WrSelOk)
        begin
            if (WrSel == TgtErr)
                MWReady = !ErrWDone;
            for (int t = 0; t < NTGT; t++)
            begin
                if (WrSel == target_t'(2'(t)))
                begin
                    WValidT[t] = MWValid;
                    MWReady    = WReadyT[t];
                end
            end
        end
    end

    // ─── Write response: from the latched target, or the hole responder ──────
    always_comb
    begin
        MBResp  = AXI_OKAY;
        MBValid = 1'b0;
        BReadyT = '0;
        if (WrBusy)
        begin
            if (WrTgt == TgtErr)
            begin
                MBResp  = AXI_DECERR;
                MBValid = ErrWDone;
            end
            for (int t = 0; t < NTGT; t++)
            begin
                if (WrTgt == target_t'(2'(t)))
                begin
                    MBResp  = axi_resp_t'(BRespT[t]);
                    MBValid = BValidT[t];
                    BReadyT[t] = MBReady;
                end
            end
        end
    end

    always_comb
    begin
        ArHs   = MARValid && MARReady;
        AwHs   = MAWValid && MAWReady;
        RHs    = MRRValid && MRReady;
        BHs    = MBValid && MBReady;
        ErrWHs = MWValid && MWReady && (WrSel == TgtErr);
    end

    // ─── Transaction state (control, reset) ──────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            RdBusy   <= 1'b0;
            WrBusy   <= 1'b0;
            ErrWDone <= 1'b0;
        end
        else
        begin
            if (ArHs)
                RdBusy <= 1'b1;
            else if (RHs && MRRLast)
                RdBusy <= 1'b0;

            if (AwHs)
                WrBusy <= 1'b1;
            else if (BHs)
                WrBusy <= 1'b0;

            if (ErrWHs && MWLast)
                ErrWDone <= 1'b1;
            else if (BHs)
                ErrWDone <= 1'b0;
        end
    end

    // ─── Latched targets and hole beat counter (payload, read behind RdBusy / WrBusy) ─
    always_ff @(posedge clk)
    begin
        if (ArHs)
        begin
            RdTgt   <= RdSel;
            ErrRCnt <= MARLen;
        end
        else if (RHs)
        begin
            ErrRCnt <= ErrRCnt - 8'd1;
        end

        if (AwHs)
            WrTgt <= AwSel;
    end

endmodule

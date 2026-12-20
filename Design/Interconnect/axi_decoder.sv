import shared_pkg::*;

// Instantiated in riscv_soc as Decoder and in bus_top as DUT.
module axi_decoder
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4,
    parameter logic [63:0] CLINT_BASE = 64'h0200_0000,
    parameter int          CLINT_LOG2 = 16,
    parameter logic [63:0] IO_BASE   = 64'h0010_0000,
    parameter logic [63:0] IO_LIMIT  = 64'h1000_1000,
    parameter logic [63:0] ROM_BASE  = 64'h0000_1000,
    parameter int          ROM_LOG2  = 12,
    parameter logic [63:0] DRAM_BASE = 64'h8000_0000,
    parameter int          DRAM_LOG2 = 26
)
(
    input  logic                  clk,
    input  logic                  rst,

    input  logic [ADDR_WIDTH-1:0] MAWAddr,
    input  logic [7:0]            MAWLen,
    input  logic [AXI_SIZE-1:0]   MAWSize,
    input  axi_burst_t            MAWBurst,
    input  logic                  MAWValid,
    output logic                  MAWReady,
    input  logic [DATA_WIDTH-1:0] MWData,
    input  logic [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                  MWLast,
    input  logic                  MWValid,
    output logic                  MWReady,
    input  logic                  MBReady,
    output axi_resp_t             MBResp,
    output logic                  MBValid,
    input  logic [ADDR_WIDTH-1:0] MARAddr,
    input  logic [7:0]            MARLen,
    input  logic [AXI_SIZE-1:0]   MARSize,
    input  axi_burst_t            MARBurst,
    input  logic                  MARValid,
    output logic                  MARReady,
    input  logic                  MRReady,
    output logic [DATA_WIDTH-1:0] MRRData,
    output axi_resp_t             MRRResp,
    output logic                  MRRLast,
    output logic                  MRRValid,

    output logic [ADDR_WIDTH-1:0] DramAWAddr,
    output logic [7:0]            DramAWLen,
    output logic [AXI_SIZE-1:0]   DramAWSize,
    output axi_burst_t            DramAWBurst,
    output logic                  DramAWValid,
    input  logic                  DramAWReady,
    output logic [DATA_WIDTH-1:0] DramWData,
    output logic [(DATA_WIDTH/8)-1:0] DramWStrb,
    output logic                  DramWLast,
    output logic                  DramWValid,
    input  logic                  DramWReady,
    output logic                  DramBReady,
    input  axi_resp_t             DramBResp,
    input  logic                  DramBValid,
    output logic [ADDR_WIDTH-1:0] DramARAddr,
    output logic [7:0]            DramARLen,
    output logic [AXI_SIZE-1:0]   DramARSize,
    output axi_burst_t            DramARBurst,
    output logic                  DramARValid,
    input  logic                  DramARReady,
    output logic                  DramRReady,
    input  logic [DATA_WIDTH-1:0] DramRData,
    input  axi_resp_t             DramRResp,
    input  logic                  DramRLast,
    input  logic                  DramRValid,

    output logic [ADDR_WIDTH-1:0] RomAWAddr,
    output logic [7:0]            RomAWLen,
    output logic [AXI_SIZE-1:0]   RomAWSize,
    output axi_burst_t            RomAWBurst,
    output logic                  RomAWValid,
    input  logic                  RomAWReady,
    output logic [DATA_WIDTH-1:0] RomWData,
    output logic [(DATA_WIDTH/8)-1:0] RomWStrb,
    output logic                  RomWLast,
    output logic                  RomWValid,
    input  logic                  RomWReady,
    output logic                  RomBReady,
    input  axi_resp_t             RomBResp,
    input  logic                  RomBValid,
    output logic [ADDR_WIDTH-1:0] RomARAddr,
    output logic [7:0]            RomARLen,
    output logic [AXI_SIZE-1:0]   RomARSize,
    output axi_burst_t            RomARBurst,
    output logic                  RomARValid,
    input  logic                  RomARReady,
    output logic                  RomRReady,
    input  logic [DATA_WIDTH-1:0] RomRData,
    input  axi_resp_t             RomRResp,
    input  logic                  RomRLast,
    input  logic                  RomRValid,

    output logic [ADDR_WIDTH-1:0] ApbAWAddr,
    output logic [7:0]            ApbAWLen,
    output logic [AXI_SIZE-1:0]   ApbAWSize,
    output axi_burst_t            ApbAWBurst,
    output logic                  ApbAWValid,
    input  logic                  ApbAWReady,
    output logic [DATA_WIDTH-1:0] ApbWData,
    output logic [(DATA_WIDTH/8)-1:0] ApbWStrb,
    output logic                  ApbWLast,
    output logic                  ApbWValid,
    input  logic                  ApbWReady,
    output logic                  ApbBReady,
    input  axi_resp_t             ApbBResp,
    input  logic                  ApbBValid,
    output logic [ADDR_WIDTH-1:0] ApbARAddr,
    output logic [7:0]            ApbARLen,
    output logic [AXI_SIZE-1:0]   ApbARSize,
    output axi_burst_t            ApbARBurst,
    output logic                  ApbARValid,
    input  logic                  ApbARReady,
    output logic                  ApbRReady,
    input  logic [DATA_WIDTH-1:0] ApbRData,
    input  axi_resp_t             ApbRResp,
    input  logic                  ApbRLast,
    input  logic                  ApbRValid,

    output logic [ADDR_WIDTH-1:0] ClintAWAddr,
    output logic [7:0]            ClintAWLen,
    output logic [AXI_SIZE-1:0]   ClintAWSize,
    output axi_burst_t            ClintAWBurst,
    output logic                  ClintAWValid,
    input  logic                  ClintAWReady,
    output logic [DATA_WIDTH-1:0] ClintWData,
    output logic [(DATA_WIDTH/8)-1:0] ClintWStrb,
    output logic                  ClintWLast,
    output logic                  ClintWValid,
    input  logic                  ClintWReady,
    output logic                  ClintBReady,
    input  axi_resp_t             ClintBResp,
    input  logic                  ClintBValid,
    output logic [ADDR_WIDTH-1:0] ClintARAddr,
    output logic [7:0]            ClintARLen,
    output logic [AXI_SIZE-1:0]   ClintARSize,
    output axi_burst_t            ClintARBurst,
    output logic                  ClintARValid,
    input  logic                  ClintARReady,
    output logic                  ClintRReady,
    input  logic [DATA_WIDTH-1:0] ClintRData,
    input  axi_resp_t             ClintRResp,
    input  logic                  ClintRLast,
    input  logic                  ClintRValid
);

    localparam int NTGT = 4;

    typedef enum logic [2:0] {
        TgtDram  = 3'd0,
        TgtRom   = 3'd1,
        TgtApb   = 3'd2,
        TgtClint = 3'd3,
        TgtErr   = 3'd4
    } target_t;

    // Returns the target port selected by the address: CLINT, APB, ROM, DRAM or the error responder.
    function automatic target_t decode (input logic [ADDR_WIDTH-1:0] Addr);
        decode = TgtErr;
        if ((Addr >> CLINT_LOG2) == (ADDR_WIDTH'(CLINT_BASE) >> CLINT_LOG2))
            decode = TgtClint;
        else if ((Addr >= ADDR_WIDTH'(IO_BASE)) && (Addr < ADDR_WIDTH'(IO_LIMIT)))
            decode = TgtApb;
        else if ((Addr >> ROM_LOG2) == (ADDR_WIDTH'(ROM_BASE) >> ROM_LOG2))
            decode = TgtRom;
        else if ((Addr >> DRAM_LOG2) == (ADDR_WIDTH'(DRAM_BASE) >> DRAM_LOG2))
            decode = TgtDram;
    endfunction:decode

    target_t RdSel;
    target_t AwSel;
    target_t RdTgt;
    target_t WrTgt;
    target_t WrSel;
    logic    WrSelOk;
    logic    RdBusy;
    logic    WrBusy;
    logic    ErrWDone;
    logic [7:0] ErrRCnt;
    logic    ArHs;
    logic    AwHs;
    logic    RHs;
    logic    BHs;
    logic    ErrWHs;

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

    // Forwards the master address, data and write channels to every target port.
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
        ClintAWAddr  = MAWAddr;
        ApbAWLen   = MAWLen;
        ClintAWLen   = MAWLen;
        ApbAWSize  = MAWSize;
        ClintAWSize  = MAWSize;
        ApbAWBurst = MAWBurst;
        ClintAWBurst = MAWBurst;
        ApbWData   = MWData;
        ClintWData   = MWData;
        ApbWStrb   = MWStrb;
        ClintWStrb   = MWStrb;
        ApbWLast   = MWLast;
        ClintWLast   = MWLast;
        ApbARAddr  = MARAddr;
        ClintARAddr  = MARAddr;
        ApbARLen   = MARLen;
        ClintARLen   = MARLen;
        ApbARSize  = MARSize;
        ClintARSize  = MARSize;
        ApbARBurst = MARBurst;
        ClintARBurst = MARBurst;

    end

    // Drives the valid and ready outputs of each target from the per-target vectors.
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
        ClintARValid = ArValidT[3];
        ClintAWValid = AwValidT[3];
        ClintWValid  = WValidT[3];
        ClintBReady  = BReadyT[3];
        ClintRReady  = RReadyT[3];

    end

    // Collects the ready, valid and last signals of the four targets into per-target vectors.
    always_comb
    begin
        ArReadyT = {ClintARReady, ApbARReady, RomARReady, DramARReady};
        AwReadyT = {ClintAWReady, ApbAWReady, RomAWReady, DramAWReady};
        WReadyT  = {ClintWReady, ApbWReady, RomWReady, DramWReady};
        BValidT  = {ClintBValid, ApbBValid, RomBValid, DramBValid};
        RValidT  = {ClintRValid, ApbRValid, RomRValid, DramRValid};
        RLastT   = {ClintRLast, ApbRLast, RomRLast, DramRLast};
        RDataT   = {ClintRData, ApbRData, RomRData, DramRData};
        RRespT   = {ClintRResp, ApbRResp, RomRResp, DramRResp};
        BRespT   = {ClintBResp, ApbBResp, RomBResp, DramBResp};

    end

    // Decodes the read and write target of the current address and holds the write target while a write is in progress.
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

    // Routes the read address to the selected target or accepts it for the error responder.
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
                if (RdSel == target_t'(3'(t)))
                begin
                    ArValidT[t] = MARValid;
                    MARReady    = ArReadyT[t];
                end
            end
        end
    end

    // Returns read data from the latched target, or from the error responder for an unmapped address.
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
                if (RdTgt == target_t'(3'(t)))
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

    // Routes the write address to the selected target or accepts it for the error responder.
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
                if (AwSel == target_t'(3'(t)))
                begin
                    AwValidT[t] = MAWValid;
                    MAWReady    = AwReadyT[t];
                end
            end
        end
    end

    // Routes the write data to the target of the write address, or discards it for the error responder.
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
                if (WrSel == target_t'(3'(t)))
                begin
                    WValidT[t] = MWValid;
                    MWReady    = WReadyT[t];
                end
            end
        end
    end

    // Returns the write response from the latched target, or from the error responder for an unmapped address.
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
                if (WrTgt == target_t'(3'(t)))
                begin
                    MBResp  = axi_resp_t'(BRespT[t]);
                    MBValid = BValidT[t];
                    BReadyT[t] = MBReady;
                end
            end
        end
    end

    // Derives the address, data and response handshake strobes of the master port.
    always_comb
    begin
        ArHs   = MARValid && MARReady;
        AwHs   = MAWValid && MAWReady;
        RHs    = MRRValid && MRReady;
        BHs    = MBValid && MBReady;
        ErrWHs = MWValid && MWReady && (WrSel == TgtErr);
    end

    // Registers the read and write busy flags and the error write done flag.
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

    // Latches the read and write targets and counts the beats of the error responder, read only behind RdBusy and WrBusy.
    always_ff @(posedge clk)
    begin
        if (ArHs)
        begin
            RdTgt   <= RdSel;
            ErrRCnt <= MARLen;
        end
        else if (RHs && (RdTgt == TgtErr))
        begin
            ErrRCnt <= ErrRCnt - 8'd1;
        end

        if (AwHs)
            WrTgt <= AwSel;
    end

endmodule

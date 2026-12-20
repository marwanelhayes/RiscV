import shared_pkg::*;

// Instantiated in riscv_soc as ApbBridge and ClintBridge and in bus_top as Bridge and ClintBridge.
module axi_apb_bridge
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4,
    parameter int OFF_W      = 26,
    parameter int NDEV       = 3,
    parameter logic [NDEV-1:0][31:0] DEV_BASE = {32'h1000_0000, 32'h0C00_0000, 32'h0010_0000},
    parameter logic [NDEV-1:0][7:0]  DEV_LOG2 = {8'd8, 8'd26, 8'd12}
)
(
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  PClk,
    input  logic                  PRst,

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

    output logic [OFF_W-1:0]      PAddr,
    output logic                  PWrite,
    output logic [31:0]           PWData,
    output logic [3:0]            PStrb,
    output logic                  PEnable,
    output logic                  PSplit,

    output logic [NDEV-1:0]       PSel,
    input  logic [NDEV-1:0][31:0] PRData,
    input  logic [NDEV-1:0]       PReady,
    input  logic [NDEV-1:0]       PSlvErr
);

    localparam bit WIDE = (DATA_WIDTH == 64);

    typedef enum logic [1:0] {
        BrIdle,
        BrBusy,
        BrResp
    } br_state_t;

    typedef enum logic [1:0] {
        ApIdle,
        ApSetup,
        ApAccess,
        ApDone
    } ap_state_t;

    br_state_t State;
    ap_state_t PState;

    logic                  Req;
    logic                  Ack;
    logic                  AckMeta;
    logic                  AckSync;
    logic                  ReqMeta;
    logic                  ReqSync;

    logic                  TakeRd;
    logic                  TakeWr;
    logic                  Accept;
    logic                  Done;
    logic [ADDR_WIDTH-1:0] AccAddr;
    logic [7:0]            AccLen;
    logic [NDEV-1:0]       AccDev;
    logic                  Bad;
    logic [63:0]           WData64;
    logic [7:0]            WStrb8;
    logic                  AccUseHi;
    logic                  AccUseLo;
    logic                  RespRd;
    logic                  RespWr;
    logic                  ARWordSel;
    logic [3:0]            WStrbHi;
    logic [3:0]            WStrbLo;

    logic [NDEV-1:0]       Dev;
    logic                  IsWrite;
    logic [OFF_W-1:0]      Base;
    logic [63:0]           WData64R;
    logic [7:0]            WStrb8R;
    logic                  UseLo;
    logic                  UseHi;

    logic                  ErrR;
    logic                  DecR;
    logic                  WDrain;
    logic [7:0]            BeatsLeft;
    logic [31:0]           RDataLo;
    logic [31:0]           RDataHi;

    logic                  Half;
    logic                  PErr;
    logic [31:0]           PRDataLo;
    logic [31:0]           PRDataHi;

    logic                  Start;
    logic [31:0]           PRDataSel;
    logic                  PReadySel;
    logic                  PSlvErrSel;
    logic                  AccessDone;
    logic [OFF_W-1:0]      OffMask;
    logic [OFF_W-4:0]      BaseIdx;
    logic                  BaseWord;
    logic [1:0]            BaseByte;
    logic                  PAddrWord;
    logic [31:0]           WDataRHi;
    logic [31:0]           WDataRLo;
    logic [3:0]            WStrbRHi;
    logic [3:0]            WStrbRLo;

    // Returns the one-hot device select that contains the address.
    function automatic logic [NDEV-1:0] dev_of (input logic [ADDR_WIDTH-1:0] Addr);
        dev_of = '0;
        for (int i = 0; i < NDEV; i++)
        begin
            if ((Addr >> DEV_LOG2[i]) == (ADDR_WIDTH'(DEV_BASE[i]) >> DEV_LOG2[i]))
                dev_of[i] = 1'b1;
        end
    endfunction:dev_of

    // Decodes the accepted transfer and the AXI handshake readies from the bridge state.
    always_comb
    begin
        TakeRd   = (State == BrIdle) && !AckSync && MARValid;
        TakeWr   = (State == BrIdle) && !AckSync && !MARValid && MAWValid && MWValid;
        Accept   = TakeRd || TakeWr;
        MARReady = (State == BrIdle) && !AckSync;
        MAWReady = TakeWr;
        Done     = (State == BrBusy) && AckSync;
        RespRd   = (State == BrResp) && !IsWrite;
        RespWr   = (State == BrResp) && IsWrite;
        MWReady  = TakeWr || (RespWr && WDrain);
    end

    // Selects the accepted address and length and flags a decode miss or burst.
    always_comb
    begin
        if (TakeRd)
        begin
            AccAddr = MARAddr;
            AccLen  = MARLen;
        end
        else
        begin
            AccAddr = MAWAddr;
            AccLen  = MAWLen;
        end
        AccDev  = dev_of(AccAddr);
        Bad     = (AccDev == '0) || (AccLen != 8'd0);
        WData64 = 64'(MWData);
        WStrb8  = 8'(MWStrb);
    end

    // Splits the address and the write strobes into word and byte fields.
    always_comb
    begin
        ARWordSel = MARAddr[2];
        WStrbHi   = WStrb8[7:4];
        WStrbLo   = WStrb8[3:0];
        BaseIdx   = Base[OFF_W-1:3];
        BaseWord  = Base[2];
        BaseByte  = Base[1:0];
        WDataRHi  = WData64R[63:32];
        WDataRLo  = WData64R[31:0];
        WStrbRHi  = WStrb8R[7:4];
        WStrbRLo  = WStrb8R[3:0];
    end

    // Selects the halves a beat uses, a write by its strobes and a read by size and address.
    always_comb
    begin
        if (TakeRd)
        begin
            AccUseHi = WIDE && (MARSize == AXI_SIZE'(3) || ARWordSel);
            AccUseLo = !WIDE || (MARSize == AXI_SIZE'(3) || !ARWordSel);
        end
        else
        begin
            AccUseHi = WIDE && (|WStrbHi);
            AccUseLo = !AccUseHi || (|WStrbLo);
        end
    end

    // Drives the APB master outputs and muxes the device responses on PCLK.
    always_comb
    begin
        OffMask    = '0;
        PRDataSel  = '0;
        PReadySel  = 1'b0;
        PSlvErrSel = 1'b0;
        for (int i = 0; i < NDEV; i++)
        begin
            if (Dev[i])
            begin
                OffMask    = OffMask | OFF_W'((64'd1 << DEV_LOG2[i]) - 64'd1);
                PRDataSel  = PRDataSel | PRData[i];
                PReadySel  = PReadySel || PReady[i];
                PSlvErrSel = PSlvErrSel || PSlvErr[i];
            end
        end
        if (WIDE)
            PAddrWord = Half;
        else
            PAddrWord = BaseWord;
        PAddr   = {BaseIdx, PAddrWord, BaseByte} & OffMask;
        PWrite  = IsWrite;
        if (Half)
            PWData = WDataRHi;
        else
            PWData = WDataRLo;
        if (!IsWrite)
            PStrb = 4'd0;
        else if (Half)
            PStrb = WStrbRHi;
        else
            PStrb = WStrbRLo;
        PEnable = (PState == ApAccess);
        PSplit  = WIDE && UseLo && UseHi;

        PSel = '0;
        if ((PState == ApSetup) || (PState == ApAccess))
            PSel = Dev;
        if (PSel == '0)
        begin
            PAddr = '0;
        end
        AccessDone = (PState == ApAccess) && PReadySel;
        Start      = (PState == ApIdle) && ReqSync;
    end

    // Drives the read data only for a valid successful read, and the AXI read and write responses only while their VALID is high.
    always_comb
    begin
        MRRValid = RespRd;
        MBValid  = RespWr && !WDrain;
        MRRData  = '0;
        MRRResp  = AXI_OKAY;
        MBResp   = AXI_OKAY;
        if (MRRValid)
        begin
            if (ErrR && DecR)
                MRRResp = AXI_DECERR;
            else if (ErrR)
                MRRResp = AXI_SLVERR;
            if (!ErrR)
            begin
                if (WIDE)
                    MRRData = DATA_WIDTH'({RDataHi, RDataLo});
                else
                    MRRData = DATA_WIDTH'(RDataLo);
            end
        end
        if (MBValid)
        begin
            if (ErrR && DecR)
                MBResp = AXI_DECERR;
            else if (ErrR)
                MBResp = AXI_SLVERR;
        end
        MRRLast = (BeatsLeft == 8'd0);
    end

    // Runs the ACLK bridge state machine and the request and acknowledge synchronizers.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State   <= BrIdle;
            Req     <= 1'b0;
            AckMeta <= 1'b0;
            AckSync <= 1'b0;
        end
        else
        begin
            AckMeta <= Ack;
            AckSync <= AckMeta;
            // Steps the bridge state through idle, busy and response.
            case (State)
                BrIdle:
                begin
                    if (Accept)
                    begin
                        if (Bad)
                        begin
                            State <= BrResp;
                        end
                        else
                        begin
                            State <= BrBusy;
                            Req   <= 1'b1;
                        end
                    end
                end
                BrBusy:
                begin
                    if (AckSync)
                    begin
                        State <= BrResp;
                        Req   <= 1'b0;
                    end
                end
                BrResp:
                begin
                    if ((MRRValid && MRReady && MRRLast) || (MBValid && MBReady))
                        State <= BrIdle;
                end
                default:
                begin
                    State <= BrIdle;
                end
            endcase
        end
    end

    // Captures the accepted AXI beat on ACLK.
    always_ff @(posedge clk)
    begin
        if (Accept)
        begin
            Dev       <= AccDev;
            IsWrite   <= TakeWr;
            Base      <= AccAddr[OFF_W-1:0];
            WData64R  <= WData64;
            WStrb8R   <= WStrb8;
            UseLo     <= AccUseLo;
            UseHi     <= AccUseHi;
            ErrR      <= Bad;
            DecR      <= (AccDev == '0);
            WDrain    <= TakeWr && !MWLast;
            BeatsLeft <= AccLen;
            RDataLo   <= 32'd0;
            RDataHi   <= 32'd0;
        end
        else
        begin
            if (Done)
            begin
                ErrR    <= PErr;
                RDataLo <= PRDataLo;
                RDataHi <= PRDataHi;
            end
            if (MWValid && MWReady && MWLast && RespWr)
                WDrain <= 1'b0;
            if (MRRValid && MRReady && !MRRLast)
                BeatsLeft <= BeatsLeft - 8'd1;
        end
    end

    // Runs the PCLK access state machine and the acknowledge and request synchronizers.
    always_ff @(posedge PClk or negedge PRst)
    begin
        if (!PRst)
        begin
            PState  <= ApIdle;
            Ack     <= 1'b0;
            ReqMeta <= 1'b0;
            ReqSync <= 1'b0;
        end
        else
        begin
            ReqMeta <= Req;
            ReqSync <= ReqMeta;
            // Steps the APB access state through idle, setup, access and done.
            case (PState)
                ApIdle:
                begin
                    if (ReqSync)
                        PState <= ApSetup;
                end
                ApSetup:
                begin
                    PState <= ApAccess;
                end
                ApAccess:
                begin
                    if (AccessDone)
                    begin
                        if (!Half && UseLo && UseHi)
                        begin
                            PState <= ApSetup;
                        end
                        else
                        begin
                            PState <= ApDone;
                            Ack    <= 1'b1;
                        end
                    end
                end
                ApDone:
                begin
                    if (!ReqSync)
                    begin
                        PState <= ApIdle;
                        Ack    <= 1'b0;
                    end
                end
                default:
                begin
                    PState <= ApIdle;
                end
            endcase
        end
    end

    // Captures the APB transfer data on PCLK.
    always_ff @(posedge PClk)
    begin
        if (Start)
        begin
            Half     <= !UseLo;
            PErr     <= 1'b0;
            PRDataLo <= 32'd0;
            PRDataHi <= 32'd0;
        end
        else if (AccessDone)
        begin
            PErr <= PErr || PSlvErrSel;
            Half <= !Half && UseLo && UseHi;
            if (!IsWrite && Half)
                PRDataHi <= PRDataSel;
            else if (!IsWrite)
                PRDataLo <= PRDataSel;
        end
    end

    logic unused_bits;

    // Ties the unused inputs into a dummy signal.
    always_comb
    begin
        unused_bits = ^{MARBurst, MAWBurst, MAWSize};
    end

endmodule

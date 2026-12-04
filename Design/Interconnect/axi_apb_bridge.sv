// =============================================================================
// axi_apb_bridge.sv
// -----------------------------------------------------------------------------
// AXI4 slave to APB4 master bridge for the SoC I/O devices (finisher, CLINT,
// PLIC, UART). The AXI side takes single beats (AMBA AXI4 IHI 0022); the APB side
// follows AMBA APB IHI 0024 with a 32-bit PWDATA / PRDATA.
//
// Responsibilities:
//   - decode the I/O address into one PSel per device from the SOC_* bases
//   - FSM Idle -> Setup -> Access -> Resp; Access waits for the device PReady
//   - RV64 (64-bit beat): strobes (writes) or size and address (reads) cover both
//     halves -> two APB transfers, low word first; only the upper half -> one
//     transfer at base + 4 from the upper lane; only the lower half -> one
//     transfer at base from the lower lane
//   - an address inside the I/O window but in no device -> SLVERR, no APB
//     transfer; AxLEN != 0 -> SLVERR on every beat, no APB transfer; a device
//     PSlvErr -> SLVERR
//   - error beats and the lane of a read that was not transferred return 0
//
// PAddr is the byte offset inside the selected device (the AXI address bits [1:0]
// are forwarded, not cleared): the UART has byte registers (reg-shift 0) and
// selects them, including read side effects (RBR pop, IIR/THRE clear), by
// PAddr[2:0], and APB4 drives PSTRB = 0 on a read, so the address is the only
// register selector. In a split 8-byte beat the beat is 8-byte aligned, so the
// low bits are 0 for both words. It is one common OFF_W-bit bus;
// each device takes its low log2(window) bits (finisher 12, CLINT 16, PLIC 26,
// UART 8) and the bridge clears the bits above the window.
//
// ponytail: one beat at a time, PSTRB zero on reads (APB4), no PPROT.
// =============================================================================
import shared_pkg::*;

module axi_apb_bridge
#(
    parameter int          DATA_WIDTH    = 32,
    parameter int          ADDR_WIDTH    = 32,
    parameter int          AXI_SIZE      = 4,
    parameter int          OFF_W         = 26,    // widest device window (PLIC, 64 MiB)
    parameter int          FINISHER_LOG2 = 12,    // device windows (log2 bytes)
    parameter int          CLINT_LOG2    = 16,
    parameter int          PLIC_LOG2     = 26,
    parameter int          UART_LOG2     = 8,
    parameter logic [31:0] FINISHER_BASE = 32'h0010_0000,
    parameter logic [31:0] CLINT_BASE    = 32'h0200_0000,
    parameter logic [31:0] PLIC_BASE     = 32'h0C00_0000,
    parameter logic [31:0] UART_BASE     = 32'h1000_0000
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                            clk,
    input  logic                            rst,   // active low, asynchronous

    // ─── AXI4 slave port (names as risc_data_memory) ─────────────────────────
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

    // ─── APB4 master: shared bus ──────────────────────────────────────────────
    output logic       [OFF_W-1:0]          PAddr, // offset inside the selected device
    output logic                            PWrite,
    output logic       [31:0]               PWData,
    output logic       [3:0]                PStrb,
    output logic                            PEnable,

    // ─── APB4 master: one select and one response set per device ─────────────
    output logic                            PSelFinisher,
    input  logic       [31:0]               PRDataFinisher,
    input  logic                            PReadyFinisher,
    input  logic                            PSlvErrFinisher,
    output logic                            PSelClint,
    input  logic       [31:0]               PRDataClint,
    input  logic                            PReadyClint,
    input  logic                            PSlvErrClint,
    output logic                            PSelPlic,
    input  logic       [31:0]               PRDataPlic,
    input  logic                            PReadyPlic,
    input  logic                            PSlvErrPlic,
    output logic                            PSelUart,
    input  logic       [31:0]               PRDataUart,
    input  logic                            PReadyUart,
    input  logic                            PSlvErrUart
);

    localparam bit WIDE      = (DATA_WIDTH == 64); // two 32-bit APB lanes per beat

    typedef enum logic [1:0] {
        BrIdle,
        BrSetup,
        BrAccess,
        BrResp
    } br_state_t;

    br_state_t State;

    // ─── Beat accepted this cycle ─────────────────────────────────────────────
    logic                  TakeRd;
    logic                  TakeWr;
    logic                  Accept;
    logic [ADDR_WIDTH-1:0] AccAddr;         // address of the accepted beat
    logic [7:0]            AccLen;
    logic [3:0]            AccDev;          // one-hot device of AccAddr, 0 = none
    logic                  Bad;             // no device, or AxLEN != 0: SLVERR, no APB transfer
    logic [63:0]           WData64;
    logic [7:0]            WStrb8;
    logic                  AccUseHi;
    logic                  AccUseLo;

    // ─── Beat registers (payload; read only behind State) ────────────────────
    logic [3:0]       Dev;                  // [0] finisher, [1] CLINT, [2] PLIC, [3] UART
    logic             IsWrite;
    logic [OFF_W-1:0] Base;                 // byte offset of the beat (AXI address, window bits)
    logic [63:0]      WData64R;
    logic [7:0]       WStrb8R;
    logic             UseLo;
    logic             UseHi;
    logic             Half;                 // current transfer: 0 lower word, 1 upper word
    logic             ErrR;
    logic             WDrain;               // write beats still to take after the first
    logic [7:0]       BeatsLeft;
    logic [31:0]      RDataLo;              // read data lanes; the lane of a transfer that did not happen reads 0
    logic [31:0]      RDataHi;

    // ─── Device response mux ──────────────────────────────────────────────────
    logic [31:0]      PRDataSel;
    logic             PReadySel;
    logic             PSlvErrSel;
    logic             AccessDone;
    logic [OFF_W-1:0] OffMask;
    logic             RespRd;
    logic             RespWr;
    logic             ARWordSel;            // MARAddr[2]: word within an 8-byte beat
    logic [3:0]       WStrbHi;
    logic [3:0]       WStrbLo;
    logic [OFF_W-4:0] BaseIdx;              // Base[OFF_W-1:3]
    logic             BaseWord;             // Base[2]
    logic [1:0]       BaseByte;             // Base[1:0]
    logic             PAddrWord;
    logic [31:0]      WDataRHi;
    logic [31:0]      WDataRLo;
    logic [3:0]       WStrbRHi;
    logic [3:0]       WStrbRLo;

    function automatic logic [3:0] dev_of (input logic [ADDR_WIDTH-1:0] Addr);
        dev_of = '0;
        if ((Addr >> FINISHER_LOG2) == (ADDR_WIDTH'(FINISHER_BASE) >> FINISHER_LOG2))
            dev_of[0] = 1'b1;
        if ((Addr >> CLINT_LOG2) == (ADDR_WIDTH'(CLINT_BASE) >> CLINT_LOG2))
            dev_of[1] = 1'b1;
        if ((Addr >> PLIC_LOG2) == (ADDR_WIDTH'(PLIC_BASE) >> PLIC_LOG2))
            dev_of[2] = 1'b1;
        if ((Addr >> UART_LOG2) == (ADDR_WIDTH'(UART_BASE) >> UART_LOG2))
            dev_of[3] = 1'b1;
    endfunction:dev_of

    // ─── Accept: reads first, a write needs AW and its first W beat together ─
    always_comb
    begin
        TakeRd   = (State == BrIdle) && MARValid;
        TakeWr   = (State == BrIdle) && !MARValid && MAWValid && MWValid;
        Accept   = TakeRd || TakeWr;
        MARReady = (State == BrIdle);
        MAWReady = TakeWr;
        RespRd   = (State == BrResp) && !IsWrite;
        RespWr   = (State == BrResp) && IsWrite;
        MWReady  = TakeWr || (RespWr && WDrain);
    end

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
        Bad     = (AccDev == 4'd0) || (AccLen != 8'd0);
        WData64 = 64'(MWData);
        WStrb8  = 8'(MWStrb);
    end

    // ─── Field splits (AXI4 A3.4.1 address, W strobes per byte lane) ──────────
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

    // Halves a beat uses (WIDE only): a write by its strobes, a read by size and address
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

    // ─── APB master outputs ───────────────────────────────────────────────────
    always_comb
    begin
        OffMask = ({OFF_W{Dev[0]}} & OFF_W'((64'd1 << FINISHER_LOG2) - 64'd1))
                | ({OFF_W{Dev[1]}} & OFF_W'((64'd1 << CLINT_LOG2) - 64'd1))
                | ({OFF_W{Dev[2]}} & OFF_W'((64'd1 << PLIC_LOG2) - 64'd1))
                | ({OFF_W{Dev[3]}} & OFF_W'((64'd1 << UART_LOG2) - 64'd1));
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
        PEnable = (State == BrAccess);

        PSelFinisher = ((State == BrSetup) || (State == BrAccess)) && Dev[0];
        PSelClint    = ((State == BrSetup) || (State == BrAccess)) && Dev[1];
        PSelPlic     = ((State == BrSetup) || (State == BrAccess)) && Dev[2];
        PSelUart     = ((State == BrSetup) || (State == BrAccess)) && Dev[3];

        PRDataSel  = ({32{Dev[0]}} & PRDataFinisher) | ({32{Dev[1]}} & PRDataClint)
                   | ({32{Dev[2]}} & PRDataPlic)     | ({32{Dev[3]}} & PRDataUart);
        PReadySel  = (Dev[0] && PReadyFinisher) || (Dev[1] && PReadyClint)
                   || (Dev[2] && PReadyPlic)    || (Dev[3] && PReadyUart);
        PSlvErrSel = (Dev[0] && PSlvErrFinisher) || (Dev[1] && PSlvErrClint)
                   || (Dev[2] && PSlvErrPlic)    || (Dev[3] && PSlvErrUart);
        AccessDone = (State == BrAccess) && PReadySel;
    end

    // ─── AXI responses ────────────────────────────────────────────────────────
    always_comb
    begin
        MRRValid = RespRd;
        if (WIDE)
            MRRData = DATA_WIDTH'({RDataHi, RDataLo});
        else
            MRRData = DATA_WIDTH'(RDataLo);
        if (ErrR)
        begin
            MRRResp = AXI_SLVERR;
            MBResp  = AXI_SLVERR;
        end
        else
        begin
            MRRResp = AXI_OKAY;
            MBResp  = AXI_OKAY;
        end
        MRRLast = (BeatsLeft == 8'd0);
        MBValid = RespWr && !WDrain;
    end

    // ─── FSM (control, reset) ─────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State <= BrIdle;
        end
        else
        begin
            case (State)
                BrIdle:
                begin
                    if (Accept)
                    begin
                        if (Bad)
                            State <= BrResp;
                        else
                            State <= BrSetup;
                    end
                end
                BrSetup:
                begin
                    State <= BrAccess;
                end
                BrAccess:
                begin
                    if (AccessDone)
                    begin
                        if (!Half && UseLo && UseHi)
                            State <= BrSetup;
                        else
                            State <= BrResp;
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

    // ─── Beat registers (no reset) ────────────────────────────────────────────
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
            Half      <= !AccUseLo;
            ErrR      <= Bad;
            WDrain    <= TakeWr && !MWLast;
            BeatsLeft <= AccLen;
            RDataLo   <= 32'd0;
            RDataHi   <= 32'd0;
        end
        else
        begin
            if (AccessDone)
            begin
                ErrR <= ErrR || PSlvErrSel;
                Half <= !Half && UseLo && UseHi;
                if (!IsWrite && Half)
                    RDataHi <= PRDataSel;
                else if (!IsWrite)
                    RDataLo <= PRDataSel;
            end
            if (MWValid && MWReady && MWLast && RespWr)
                WDrain <= 1'b0;
            if (MRRValid && MRReady && !MRRLast)
                BeatsLeft <= BeatsLeft - 8'd1;
        end
    end

    // ─── Unused AXI fields ────────────────────────────────────────────────────
    // Burst type (single beats), AW size (writes use strobes)
    logic unused_bits;

    always_comb
    begin
        unused_bits = ^{MARBurst, MAWBurst, MAWSize};
    end

endmodule

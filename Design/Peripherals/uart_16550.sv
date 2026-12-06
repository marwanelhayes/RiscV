// =============================================================================
// uart_16550.sv
// -----------------------------------------------------------------------------
// 16550-compatible console UART (subset) behind an APB4 slave port. Register
// set as used by Linux serial_reg.h / 8250_of.c and OpenSBI (ns16550a), see
// the 16550 datasheet.
//
// reg-shift = 0: byte register n (offset n, 0..7) sits in byte lane n%4 of
// PRData / PWData, word n/4 = PAddr[2]. A write stores every register whose
// lane is strobed in PStrb. A read returns the whole word; the read side
// effect (RBR pop, IIR read) belongs to the register PAddr[2:0] only.
// Offsets >= 8 read 0, writes are ignored. TX is instantaneous: a THR write
// emits TxByte / TxValid (one cycle). RX bytes come from the bench on
// RxByte / RxValid.
//
// Responsibilities:
//   - RBR/THR, IER, IIR/FCR, LCR, MCR, LSR, MSR, SCR, DLL/DLM (DLAB)
//   - RX FIFO of RX_DEPTH bytes, DR = FIFO not empty
//   - THRE interrupt: ThrePending set by a THR write and by IER.ETBEI 0->1,
//     cleared by an IIR read that reports THRE (no interrupt storm)
//   - Irq = (IER.ERBFI & DR) | (IER.ETBEI & ThrePending) -> PLIC source 10
//
// ponytail: an RX byte that arrives with the FIFO full is dropped (no overrun
// flag, LSR.OE does not exist); add OE and a drop counter if software needs it.
// =============================================================================
import shared_pkg::*;

module uart_16550
#(
    parameter int OFF_W    = 8,   // 256 B window
    parameter int RX_DEPTH = 16
)
(
    // ─── Clock and reset ──────────────────────────────────────────────────────
    input  logic                clk,
    input  logic                rst,            // active low, asynchronous

    // ─── APB4 slave port ──────────────────────────────────────────────────────
    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic [OFF_W-1:0]    PAddr,          // offset inside the device
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,         // always 1 (no wait states)
    output logic                PSlvErr,        // always 0

    // ─── Console ──────────────────────────────────────────────────────────────
    output logic [7:0]          TxByte,         // byte of the last THR write
    output logic                TxValid,        // one cycle per THR write
    input  logic [7:0]          RxByte,         // from the bench (keyboard script)
    input  logic                RxValid,
    output logic                Irq             // PLIC source
);

    localparam int                PTR_W     = $clog2(RX_DEPTH);
    localparam int                CNT_W     = $clog2(RX_DEPTH) + 1;
    localparam logic [CNT_W-1:0]  FULL      = CNT_W'(RX_DEPTH);

    localparam logic [7:0]        MSR_VALUE = 8'hB0;           // CTS, DSR, DCD set

    always_comb
    begin
        PReady  = 1'b1;
        PSlvErr = 1'b0;
    end

    // ─── State ────────────────────────────────────────────────────────────────
    logic [3:0]         Ier;                    // 3 EDSSI, 2 ELSI, 1 ETBEI, 0 ERBFI
    logic               FifoEn;                 // FCR bit 0
    logic [7:0]         Lcr;                    // bit 7 = DLAB
    logic [7:0]         Mcr;
    logic [7:0]         Scr;
    logic [7:0]         Dll;
    logic [7:0]         Dlm;
    logic               ThrePending;
    logic [CNT_W-1:0]   RxCount;
    logic [PTR_W-1:0]   RdPtr;
    logic [PTR_W-1:0]   WrPtr;
    logic [7:0]         RxMem [RX_DEPTH];

    // ─── Named fields ─────────────────────────────────────────────────────────
    logic Dlab;
    logic IerErbfi;
    logic IerEtbei;
    logic Dr;

    always_comb
    begin
        Dlab     = Lcr[7];
        IerErbfi = Ier[0];
        IerEtbei = Ier[1];
        Dr       = (RxCount != '0);
    end

    // ─── Access decode ────────────────────────────────────────────────────────
    logic       Access;                         // APB access cycle
    logic       InWin;                          // offset 0..7
    logic       WordSel;                        // 0: registers 0..3, 1: registers 4..7
    logic [2:0] RegSel;                         // register of a read (side effects)
    logic [OFF_W-4:0] AddrHigh;                 // PAddr bits above the 8-byte register window

    always_comb
    begin
        AddrHigh = PAddr[OFF_W-1:3];
        Access   = PSel && PEnable;
        InWin    = (AddrHigh == '0);
        WordSel  = PAddr[2];
        RegSel   = PAddr[2:0];
    end

    // Register n is written from lane n%4 of word n/4 when PStrb[n%4] is set
    logic [7:0]       WrEn;
    logic [3:0][7:0]  WrByte;                   // lane bytes of PWData

    always_comb
    begin
        WrEn   = '0;
        WrByte = PWData;
        for (int Lane = 0; Lane < 4; Lane++)
        begin
            WrEn[Lane]     = Access && PWrite && InWin && !WordSel && PStrb[Lane];
            WrEn[Lane + 4] = Access && PWrite && InWin &&  WordSel && PStrb[Lane];
        end
    end

    logic       NewIerEtbei;
    logic [3:0] NewIer;
    logic       NewFifoEn;

    always_comb
    begin
        NewIerEtbei = WrByte[1][1];
        NewIer      = WrByte[1][3:0];
        NewFifoEn   = WrByte[2][0];
    end

    // ─── Read side ────────────────────────────────────────────────────────────
    logic [7:0] RbrData;
    logic [7:0] Iir;
    logic [7:0] Lsr;
    logic [7:0] Msr;
    logic       RxIntr;
    logic       ThreIntr;

    logic [3:0] IirId;

    always_comb
    begin
        RxIntr   = IerErbfi && Dr;
        ThreIntr = IerEtbei && ThrePending;
        Irq      = RxIntr || ThreIntr;

        if (Dr)
            RbrData = RxMem[RdPtr];
        else
            RbrData = 8'h00;
        // IIR: ID 0x04 RX data > 0x02 THR empty > 0x01 none; [7:6] = 11 with FIFOs on
        if (RxIntr)
            IirId = 4'h4;
        else if (ThreIntr)
            IirId = 4'h2;
        else
            IirId = 4'h1;
        Iir = {FifoEn, FifoEn, 2'b00, IirId};
        // LSR = {0, TEMT, THRE, 0000, DR}; TX is instantaneous so TEMT = THRE = 1
        Lsr = {1'b0, 1'b1, 1'b1, 4'b0000, Dr};
        Msr = MSR_VALUE;
    end

    logic [7:0][7:0] RegRd;

    always_comb
    begin
        if (Dlab)
        begin
            RegRd[0] = Dll;
            RegRd[1] = Dlm;
        end
        else
        begin
            RegRd[0] = RbrData;
            RegRd[1] = {4'h0, Ier};
        end
        RegRd[2] = Iir;
        RegRd[3] = Lcr;
        RegRd[4] = Mcr;
        RegRd[5] = Lsr;
        RegRd[6] = Msr;
        RegRd[7] = Scr;
        PRData   = '0;
        if (InWin)
        begin
            if (WordSel)
                PRData = {RegRd[7], RegRd[6], RegRd[5], RegRd[4]};
            else
                PRData = {RegRd[3], RegRd[2], RegRd[1], RegRd[0]};
        end
    end

    // ─── Events ───────────────────────────────────────────────────────────────
    logic RdAccess;
    logic RxPop;
    logic RxPush;
    logic ThrWrite;
    logic IerWrite;
    logic ClrThre;

    always_comb
    begin
        RdAccess = Access && !PWrite && InWin;
        RxPop    = RdAccess && (RegSel == 3'd0) && !Dlab && Dr;
        RxPush   = RxValid && (RxCount != FULL);      // full: byte dropped
        ThrWrite = WrEn[0] && !Dlab;
        IerWrite = WrEn[1] && !Dlab;
        ClrThre  = RdAccess && (RegSel == 3'd2) && !RxIntr && ThreIntr;
    end

    function automatic logic [PTR_W-1:0] next_ptr (input logic [PTR_W-1:0] Ptr);
        if (Ptr == PTR_W'(RX_DEPTH - 1))
            return '0;
        else
            return Ptr + 1'b1;
    endfunction

    // ─── Control state (reset) ────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            Ier         <= '0;
            FifoEn      <= 1'b0;
            Lcr         <= '0;
            Mcr         <= '0;
            Scr         <= '0;
            Dll         <= '0;
            Dlm         <= '0;
            ThrePending <= 1'b0;
            TxValid     <= 1'b0;
            RxCount     <= '0;
            RdPtr       <= '0;
            WrPtr       <= '0;
        end
        else
        begin
            TxValid <= ThrWrite;
            if (IerWrite)
            begin
                Ier <= NewIer;
            end
            if (WrEn[0] && Dlab)
            begin
                Dll <= WrByte[0];
            end
            if (WrEn[1] && Dlab)
            begin
                Dlm <= WrByte[1];
            end
            if (WrEn[2])
            begin
                FifoEn <= NewFifoEn;
            end
            if (WrEn[3])
            begin
                Lcr <= WrByte[3];
            end
            if (WrEn[4])
            begin
                Mcr <= WrByte[0];
            end
            if (WrEn[7])
            begin
                Scr <= WrByte[3];
            end
            // THRE interrupt: set by a THR write or ETBEI 0 -> 1, cleared by an IIR read reporting it
            if (ThrWrite || (IerWrite && NewIerEtbei && !IerEtbei))
            begin
                ThrePending <= 1'b1;
            end
            else if (ClrThre)
            begin
                ThrePending <= 1'b0;
            end
            if (RxPush && !RxPop)
            begin
                RxCount <= RxCount + 1'b1;
            end
            else if (!RxPush && RxPop)
            begin
                RxCount <= RxCount - 1'b1;
            end
            if (RxPush)
            begin
                WrPtr <= next_ptr(WrPtr);
            end
            if (RxPop)
            begin
                RdPtr <= next_ptr(RdPtr);
            end
        end
    end

    // ─── Payload (no reset: read only behind RxCount / TxValid) ───────────────
    always_ff @(posedge clk)
    begin
        if (RxPush)
        begin
            RxMem[WrPtr] <= RxByte;
        end
    end

    always_ff @(posedge clk)
    begin
        if (ThrWrite)
        begin
            TxByte <= WrByte[0];
        end
    end

    // Registers 5, 6 are read only; FCR bits 7:1 are accepted and not stored
    logic unused_bits;

    always_comb
    begin
        unused_bits = ^{WrEn[6:5], WrByte[2][7:1]};
    end

endmodule

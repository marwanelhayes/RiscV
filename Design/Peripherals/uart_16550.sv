import shared_pkg::*;

// Instantiated in riscv_soc as Uart and in uart_top as DUT.
module uart_16550
#(
    parameter int OFF_W    = 8,
    parameter int RX_DEPTH = 16
)
(
    input  logic                clk,
    input  logic                rst,

    input  logic                PSel,
    input  logic                PEnable,
    input  logic                PWrite,
    input  logic [OFF_W-1:0]    PAddr,
    input  logic [31:0]         PWData,
    input  logic [3:0]          PStrb,
    output logic [31:0]         PRData,
    output logic                PReady,
    output logic                PSlvErr,

    output logic [7:0]          TxByte,
    output logic                TxValid,
    input  logic [7:0]          RxByte,
    input  logic                RxValid,
    output logic                Irq
);

    localparam int                PTR_W     = $clog2(RX_DEPTH);
    localparam int                CNT_W     = $clog2(RX_DEPTH) + 1;
    localparam logic [CNT_W-1:0]  FULL      = CNT_W'(RX_DEPTH);

    localparam logic [3:0]        MSR_LINES = 4'hB;

    // Ties the APB ready high and the slave error low.
    always_comb
    begin
        PReady  = 1'b1;
        PSlvErr = 1'b0;
    end

    logic [3:0]         Ier;
    logic               FifoEn;
    logic [7:0]         Lcr;
    logic [5:0]         Mcr;
    logic [3:0]         MsrLast;
    logic [3:0]         MsrDelta;
    logic [7:0]         Scr;
    logic [7:0]         Dll;
    logic [7:0]         Dlm;
    logic               ThrePending;
    logic [CNT_W-1:0]   RxCount;
    logic [PTR_W-1:0]   RdPtr;
    logic [PTR_W-1:0]   WrPtr;
    logic [7:0]         RxMem [RX_DEPTH];
    logic               Oe;

    logic Dlab;
    logic IerErbfi;
    logic IerEtbei;
    logic IerElsi;
    logic IerEdssi;
    logic Loop;
    logic Dr;

    // Decodes the divisor latch access bit, the interrupt enables, the loopback bit and the data-ready flag from the registers.
    always_comb
    begin
        Dlab     = Lcr[7];
        IerErbfi = Ier[0];
        IerEtbei = Ier[1];
        IerElsi  = Ier[2];
        IerEdssi = Ier[3];
        Loop     = Mcr[4];
        Dr       = (RxCount != '0);
    end

    logic       Access;
    logic       InWin;
    logic       WordSel;
    logic [2:0] RegSel;
    logic [OFF_W-4:0] AddrHigh;

    // Decodes the APB address into window, word select and register select.
    always_comb
    begin
        AddrHigh = PAddr[OFF_W-1:3];
        Access   = PSel && PEnable;
        InWin    = (AddrHigh == '0);
        WordSel  = PAddr[2];
        RegSel   = PAddr[2:0];
    end

    logic [7:0]       WrEn;
    logic [3:0][7:0]  WrByte;

    // Expands the APB byte strobes into per-register write enables and write bytes.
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

    // Takes the next transmit-empty interrupt enable, interrupt enable and FIFO enable from the written bytes.
    always_comb
    begin
        NewIerEtbei = WrByte[1][1];
        NewIer      = WrByte[1][3:0];
        NewFifoEn   = WrByte[2][0];
    end

    logic [7:0] RbrData;
    logic [7:0] Iir;
    logic [7:0] Lsr;
    logic [7:0] Msr;
    logic       RxIntr;
    logic       ThreIntr;
    logic       RlsIntr;
    logic       MsIntr;
    logic [3:0] MsrLines;
    logic [3:0] MsrChange;

    // Selects the modem status lines, looped from the modem control outputs in loopback, and finds their changes.
    always_comb
    begin
        if (Loop)
            MsrLines = {Mcr[3], Mcr[2], Mcr[0], Mcr[1]};
        else
            MsrLines = MSR_LINES;
        MsrChange    = MsrLines ^ MsrLast;
        MsrChange[2] = MsrLast[2] && !MsrLines[2];
    end

    logic [3:0] IirId;

    // Derives the line status, receive, transmit and modem status interrupts, the interrupt identification, the line status and the modem status.
    always_comb
    begin
        RxIntr   = IerErbfi && Dr;
        ThreIntr = IerEtbei && ThrePending;
        RlsIntr  = IerElsi && Oe;
        MsIntr   = IerEdssi && (MsrDelta != '0);
        Irq      = RlsIntr || RxIntr || ThreIntr || MsIntr;

        if (Dr)
            RbrData = RxMem[RdPtr];
        else
            RbrData = 8'h00;
        if (RlsIntr)
            IirId = 4'h6;
        else if (RxIntr)
            IirId = 4'h4;
        else if (ThreIntr)
            IirId = 4'h2;
        else if (MsIntr)
            IirId = 4'h0;
        else
            IirId = 4'h1;
        Iir = {FifoEn, FifoEn, 2'b00, IirId};
        Lsr = {1'b0, 1'b1, 1'b1, 3'b000, Oe, Dr};
        Msr = {MsrLines, MsrDelta};
    end

    logic [7:0][7:0] RegRd;

    // Assembles the register read values and the APB read data of the selected word.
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
        RegRd[4] = {2'b00, Mcr};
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

    logic             RdAccess;
    logic             RxPop;
    logic             RxClear;
    logic             InValid;
    logic [7:0]       InByte;
    logic [CNT_W-1:0] Limit;
    logic             RxFull;
    logic             RxPush;
    logic             RxOverrun;
    logic             LsrRead;
    logic             MsrRead;
    logic             ThrWrite;
    logic             IerWrite;
    logic             ClrThre;

    // Decodes the read and write accesses into pop, clear, status read, transmit write, interrupt enable write and interrupt clear strobes.
    always_comb
    begin
        RdAccess = Access && !PWrite && InWin;
        RxPop    = RdAccess && (RegSel == 3'd0) && !Dlab && Dr;
        RxClear  = WrEn[2] && ((NewFifoEn != FifoEn) || (NewFifoEn && WrByte[2][1]));
        LsrRead  = RdAccess && (RegSel == 3'd5);
        MsrRead  = RdAccess && (RegSel == 3'd6);
        ThrWrite = WrEn[0] && !Dlab;
        IerWrite = WrEn[1] && !Dlab;
        ClrThre  = RdAccess && (RegSel == 3'd2) && !RlsIntr && !RxIntr && ThreIntr;
    end

    // Takes the received byte from the line or, in loopback, from the transmit write, and decides push and overrun.
    always_comb
    begin
        if (Loop)
        begin
            InValid = ThrWrite;
            InByte  = WrByte[0];
        end
        else
        begin
            InValid = RxValid;
            InByte  = RxByte;
        end
        if (FifoEn)
            Limit = FULL;
        else
            Limit = CNT_W'(1);
        RxFull    = (RxCount == Limit);
        RxPush    = InValid && (!RxFull || RxPop || RxClear);
        RxOverrun = InValid && RxFull && !RxPop && !RxClear;
    end

    // Returns the receive FIFO pointer incremented with wrap at RX_DEPTH.
    function automatic logic [PTR_W-1:0] next_ptr (input logic [PTR_W-1:0] Ptr);
        if (Ptr == PTR_W'(RX_DEPTH - 1))
            return '0;
        else
            return Ptr + 1'b1;
    endfunction

    // Registers the control state: divisor, line control, interrupt enables, FIFO pointers, counts, the overrun flag and the transmit flags.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            Ier         <= '0;
            FifoEn      <= 1'b0;
            Lcr         <= '0;
            Mcr         <= '0;
            MsrLast     <= MSR_LINES;
            MsrDelta    <= '0;
            Scr         <= '0;
            Dll         <= '0;
            Dlm         <= '0;
            ThrePending <= 1'b0;
            TxValid     <= 1'b0;
            RxCount     <= '0;
            Oe          <= 1'b0;
            RdPtr       <= '0;
            WrPtr       <= '0;
        end
        else
        begin
            TxValid <= ThrWrite && !Loop;
            MsrLast <= MsrLines;
            if (MsrRead)
            begin
                MsrDelta <= MsrChange;
            end
            else
            begin
                MsrDelta <= MsrDelta | MsrChange;
            end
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
                Mcr <= WrByte[0][5:0];
            end
            if (WrEn[7])
            begin
                Scr <= WrByte[3];
            end
            if (ThrWrite || (IerWrite && NewIerEtbei && !IerEtbei))
            begin
                ThrePending <= 1'b1;
            end
            else if (ClrThre)
            begin
                ThrePending <= 1'b0;
            end
            if (RxOverrun)
            begin
                Oe <= 1'b1;
            end
            else if (LsrRead)
            begin
                Oe <= 1'b0;
            end
            if (RxClear)
            begin
                RxCount <= CNT_W'(RxPush);
            end
            else if (RxPush && !RxPop)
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
            if (RxClear)
            begin
                RdPtr <= WrPtr;
            end
            else if (RxPop)
            begin
                RdPtr <= next_ptr(RdPtr);
            end
        end
    end

    // Writes a received byte into the receive memory, over the unread byte on a single-register overrun; no reset, read only behind RxCount.
    always_ff @(posedge clk)
    begin
        if (RxPush)
        begin
            RxMem[WrPtr] <= InByte;
        end
        else if (RxOverrun && !FifoEn)
        begin
            RxMem[RdPtr] <= InByte;
        end
    end

    // Latches the transmit byte on a write to the transmit holding register without reset, read only behind TxValid.
    always_ff @(posedge clk)
    begin
        if (ThrWrite)
        begin
            TxByte <= WrByte[0];
        end
    end

    logic unused_bits;

    // Consumes the write bytes that the register file ignores.
    always_comb
    begin
        unused_bits = ^{WrEn[6:5], WrByte[2][7:2]};
    end

endmodule

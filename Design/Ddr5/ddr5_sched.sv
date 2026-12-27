import ddr5_pkg::*;

// Instantiated in ddr5_ctrl.
module ddr5_sched
(
    input  logic         DfiClk,
    input  logic         DfiRst,

    input  logic         Open,
    input  timing_t      Timing,

    input  logic         ReqEmpty,
    input  req_t         ReqData,
    output logic         ReqRdEn,

    input  logic         RefPending,
    output logic         RefSent,

    output cmd_t         SchedCmd,
    output logic [255:0] SchedData,
    output logic [31:0]  SchedStrb
);

    logic [1:0]       ReqBankGroup;
    logic [1:0]       ReqBank;
    logic [15:0]      ReqRow;
    logic [5:0]       ReqColumn;
    logic [3:0]       ReqBankIdx;

    logic             ColPend;
    logic             OpenWrite;
    logic [1:0]       OpenGroup;
    logic [1:0]       OpenBank;
    logic [3:0]       OpenIdx;

    logic             ActGo;
    logic             ColGo;
    logic             RefGo;
    cmd_t             NextCmd;

    logic [15:0][5:0] BankCount;
    logic [15:0][5:0] NextBankCount;
    logic [15:0]      BankBusy;
    logic [5:0]       ColBankLoad;
    logic [3:0][5:0]  WtrCount;
    logic [3:0][5:0]  NextWtrCount;
    logic [3:0]       WtrBusy;
    logic [5:0]       WtrLoad;
    logic [5:0]       RcdCount;
    logic [5:0]       NextRcdCount;
    logic             RcdBusy;
    logic [8:0]       RfcCount;
    logic [8:0]       NextRfcCount;
    logic             RfcBusy;
    logic             unused_bits;

    // Marks the timing values of the other modules as unused.
    always_comb
    begin
        unused_bits = ^{Timing.TInit1, Timing.TInit3, Timing.TInit4, Timing.TXpr, Timing.TMrw, Timing.TMrd, Timing.TZqCal,
                        Timing.TZqLat, Timing.TDllk, Timing.TRefi};
    end

    // Splits the block address of the request at the head of the queue.
    always_comb
    begin
        ReqRow       = ReqData.Block[25:10];
        ReqBank      = ReqData.Block[9:8];
        ReqColumn    = ReqData.Block[7:2];
        ReqBankGroup = ReqData.Block[1:0];
        ReqBankIdx   = {ReqBankGroup, ReqBank};
        OpenIdx      = {OpenGroup, OpenBank};
    end

    // Decides whether an ACT, a column command or a refresh starts in this clock.
    always_comb
    begin
        ActGo = 1'b0;
        ColGo = 1'b0;
        RefGo = 1'b0;
        if (ColPend)
        begin
            if (!RcdBusy && (OpenWrite || !WtrBusy[OpenGroup]))
            begin
                ColGo = 1'b1;
            end
        end
        else if (Open && !RfcBusy)
        begin
            if (RefPending)
            begin
                if (BankBusy == '0)
                begin
                    RefGo = 1'b1;
                end
            end
            else if (!ReqEmpty && !BankBusy[ReqBankIdx])
            begin
                ActGo = 1'b1;
            end
        end
        ReqRdEn = ColGo;
    end

    // Builds the command of the decision.
    always_comb
    begin
        NextCmd = '0;
        if (ActGo)
        begin
            NextCmd.Cmd       = CMD_ACT;
            NextCmd.BankGroup = ReqBankGroup;
            NextCmd.Bank      = ReqBank;
            NextCmd.Row       = ReqRow;
        end
        if (ColGo)
        begin
            NextCmd.Cmd       = CMD_RD;
            NextCmd.BankGroup = OpenGroup;
            NextCmd.Bank      = OpenBank;
            NextCmd.Column    = ReqColumn;
            if (OpenWrite)
            begin
                NextCmd.Cmd     = CMD_WR;
                NextCmd.Partial = !(&ReqData.Strb);
            end
        end
        if (RefGo)
        begin
            NextCmd.Cmd = CMD_REF;
        end
    end

    // Counts each bank down to its next ACT and keeps the longest time that applies.
    always_comb
    begin
        ColBankLoad = Timing.TRdA - 6'd1;
        if (OpenWrite)
        begin
            ColBankLoad = Timing.TWrA - 6'd1;
        end
        for (int i = 0; i < 16; i++)
        begin
            NextBankCount[i] = BankCount[i];
            if (BankBusy[i])
            begin
                NextBankCount[i] = BankCount[i] - 6'd1;
            end
            if (ActGo && (ReqBankIdx == 4'(i)))
            begin
                NextBankCount[i] = Timing.TRc - 6'd1;
            end
            if (ColGo && (OpenIdx == 4'(i)) && (ColBankLoad > NextBankCount[i]))
            begin
                NextBankCount[i] = ColBankLoad;
            end
        end
    end

    // Counts each bank group down to its next READ after a WRITE.
    always_comb
    begin
        WtrLoad = '0;
        for (int i = 0; i < 4; i++)
        begin
            NextWtrCount[i] = WtrCount[i];
            if (WtrBusy[i])
            begin
                NextWtrCount[i] = WtrCount[i] - 6'd1;
            end
            WtrLoad = Timing.TWtrS - 6'd1;
            if (OpenGroup == 2'(i))
            begin
                WtrLoad = Timing.TWtrL - 6'd1;
            end
            if (ColGo && OpenWrite && (WtrLoad > NextWtrCount[i]))
            begin
                NextWtrCount[i] = WtrLoad;
            end
        end
    end

    // Counts down from ACT to the column command and from REFab to the next command.
    always_comb
    begin
        NextRcdCount = RcdCount;
        if (RcdBusy)
        begin
            NextRcdCount = RcdCount - 6'd1;
        end
        if (ActGo)
        begin
            NextRcdCount = Timing.TRcd - 6'd1;
        end
        NextRfcCount = RfcCount;
        if (RfcBusy)
        begin
            NextRfcCount = RfcCount - 9'd1;
        end
        if (RefGo)
        begin
            NextRfcCount = Timing.TRfc1 - 9'd1;
        end
    end

    // Registers the counts together with their nonzero flags.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            BankCount <= '0;
            BankBusy  <= '0;
            WtrCount  <= '0;
            WtrBusy   <= '0;
            RcdCount  <= '0;
            RcdBusy   <= 1'b0;
            RfcCount  <= '0;
            RfcBusy   <= 1'b0;
        end
        else
        begin
            BankCount <= NextBankCount;
            for (int i = 0; i < 16; i++)
            begin
                BankBusy[i] <= (NextBankCount[i] != '0);
            end
            WtrCount <= NextWtrCount;
            for (int i = 0; i < 4; i++)
            begin
                WtrBusy[i] <= (NextWtrCount[i] != '0);
            end
            RcdCount <= NextRcdCount;
            RcdBusy  <= (NextRcdCount != '0);
            RfcCount <= NextRfcCount;
            RfcBusy  <= (NextRfcCount != '0);
        end
    end

    // Remembers the open request from its ACT to its column command.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            ColPend   <= 1'b0;
            OpenWrite <= 1'b0;
            OpenGroup <= '0;
            OpenBank  <= '0;
        end
        else if (ActGo)
        begin
            ColPend   <= 1'b1;
            OpenWrite <= ReqData.Write;
            OpenGroup <= ReqBankGroup;
            OpenBank  <= ReqBank;
        end
        else if (ColGo)
        begin
            ColPend <= 1'b0;
        end
    end

    // Registers the command and the refresh acknowledge.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            SchedCmd <= '0;
            RefSent  <= 1'b0;
        end
        else
        begin
            SchedCmd <= NextCmd;
            RefSent  <= RefGo;
        end
    end

    // Takes the data and strobes of the request with its column command.
    always_ff @(posedge DfiClk)
    begin
        if (ColGo)
        begin
            SchedData <= ReqData.Data;
            SchedStrb <= ReqData.Strb;
        end
    end

endmodule

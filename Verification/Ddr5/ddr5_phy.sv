import ddr5_tb_pkg::*;

// Instantiated in ddr5_top and ddr5_trace_top as Phy.
module ddr5_phy
(
    ddr5_phy_interface intf,
    input logic        Ck
);

    localparam longint N_RCD = ddr5_nck(64'd16_250);
    localparam longint N_RP  = ddr5_nck(64'd16_250);
    localparam longint N_RAS = ddr5_nck(64'd32_000);
    localparam longint N_RTP = ddr5_nck(64'd7_500, 12);
    localparam longint N_WR  = ddr5_nck(64'd30_000);
    localparam longint N_MRD = ddr5_nck(64'd14_000, 16);
    localparam longint N_RFC = ddr5_nck(64'd295_000);
    localparam longint CL    = 26;
    localparam longint CWL   = 24;

    localparam longint COL_AT    = ((N_RCD + 3) / 4) * 4;
    localparam longint RD_PRE    = (COL_AT + N_RTP > N_RAS) ? COL_AT + N_RTP : N_RAS;
    localparam longint WR_PRE    = (COL_AT + CWL + 8 + N_WR > N_RAS) ? COL_AT + CWL + 8 + N_WR : N_RAS;
    localparam longint RD_DATA   = COL_AT + 2 + CL;
    localparam longint WR_DATA   = COL_AT + 2 + CWL;
    localparam longint RD_END    = (RD_PRE + 2 + N_RP > RD_DATA + 8) ? RD_PRE + 2 + N_RP : RD_DATA + 8;
    localparam longint WR_END    = WR_PRE + 2 + N_RP;
    localparam longint MRW_END   = 2 + N_MRD;
    localparam longint REF_END   = N_RFC;
    localparam longint TRAIN_MIN = (N_MRD + 2 + 3) / 4;

    localparam logic [13:0] ACT_CA1 = {4'b0000, 4'hF, 4'hF, 2'b00};
    localparam logic [13:0] ACT_CA2 = 14'h0FFF;
    localparam logic [13:0] RD_CA1  = {4'b0000, 4'hF, 1'b1, 5'b11101};
    localparam logic [13:0] WR_CA1  = {4'b0000, 4'hF, 1'b1, 5'b01101};
    localparam logic [13:0] MRW_CA1 = {1'b0, 8'd8, 5'b00101};
    localparam logic [13:0] MRW_CA2 = 14'h0008;
    localparam logic [13:0] REF_CA  = 14'h0013;

    bit               InjToggle;
    bit               InjSeen;
    int unsigned      InjKind;
    longint           InjOff = -1;
    bit               TrainRef;
    bit               TrainSent;
    longint           TrainWait;
    bit               PopSecond;
    int unsigned      GapLeft;

    logic             LinkResetN;
    logic             LinkCsN;
    logic [13:0]      LinkCa;
    logic             LinkWrEn;
    logic [31:0]      LinkWrData;
    logic [3:0]       LinkWrMask;
    logic             RdValid;
    logic [31:0]      RdData;

    logic             CapResetN;
    logic             PrevResetN;
    logic [3:0]       CapCsN;
    logic [3:0][13:0] CapCa;
    logic             CapWrEn;
    logic [127:0]     CapWrData;
    logic [15:0]      CapWrMask;
    bit               CapToggle;
    bit               SeenToggle;

    int               Phase = 3;
    int unsigned      RiseDelay = 0;
    bit [6:0]         HistWr;
    int               HistPhase [7];
    int               Shift;
    logic [36:0]      Slot [16] = '{default: '0};
    int               Head;

    logic [127:0]     Word;
    int               Fill;
    bit               SecondWord;
    longint           Delay;
    longint           Cyc;
    logic [127:0]     DataQ [$];
    longint           DueQ [$];

    bit               Stage;
    int unsigned      TrainCnt;

    ddr5_device Device
    (
        .Ck       (Ck),
        .ResetN   (LinkResetN),
        .CsN      (LinkCsN),
        .Ca       (LinkCa),
        .WrEn     (LinkWrEn),
        .WrData   (LinkWrData),
        .WrMask   (LinkWrMask),
        .ShortInit(intf.ShortInit),
        .TrainRef (TrainRef),
        .RdValid  (RdValid),
        .RdData   (RdData)
    );

    // Gives the PHY outputs their idle level at time zero.
    initial
    begin
        intf.DfiRdValid = 1'b0;
        intf.TrainDone  = 1'b0;
    end

    // Captures the command and write port once per controller clock.
    always @(posedge intf.DfiClk)
    begin
        CapResetN  <= intf.DfiResetN;
        PrevResetN <= CapResetN;
        CapCsN     <= intf.DfiCsN;
        CapCa      <= intf.DfiCa;
        CapWrEn    <= intf.DfiWrEn;
        CapWrData  <= intf.DfiWrData;
        CapWrMask  <= intf.DfiWrMask;
        CapToggle  <= !CapToggle;
    end

    // Places the captured write word at the phase of its WRITE, CWL after the second half.
    task automatic load_cycle();
        HistWr = HistWr << 1;
        for (int i = 6; i > 0; i--)
        begin
            HistPhase[i] = HistPhase[i-1];
        end
        for (int p = 0; p < 4; p++)
        begin
            if ((CapCsN[p] === 1'b0) && (ddr5_decode(CapCa[p]) == DDR5_WR))
            begin
                HistWr[0]    = 1'b1;
                HistPhase[0] = p;
            end
        end
        if (HistWr[5])
        begin
            Shift = HistPhase[5];
        end
        else if (HistWr[6])
        begin
            Shift = HistPhase[6];
        end
        if (CapWrEn === 1'b1)
        begin
            for (int j = 0; j < 4; j++)
            begin
                Slot[(Head + 6 + Shift + j) % 16] = {1'b1, CapWrMask[4*j +: 4], CapWrData[32*j +: 32]};
            end
        end
    endtask:load_cycle

    // Returns the device clocks from the start of the last training command until all its times have elapsed.
    function automatic longint train_end(int unsigned kind);
        // Selects the time of the command kind.
        case (kind)
            1:       return RD_END;
            2:       return WR_END;
            3:       return MRW_END;
            default: return REF_END;
        endcase
    endfunction:train_end

    // Drives one device clock of a command that starts at the given offset.
    task automatic drive_command(longint start, logic [13:0] ca1, logic [13:0] ca2);
        longint n;
        n = InjOff - start;
        if ((n >= 0) && (n < 4))
        begin
            LinkCsN = n != 0;
            LinkCa  = ca1;
            if (n >= 2)
            begin
                LinkCa = ca2;
            end
        end
    endtask:drive_command

    // Puts the last training command of the PHY on the device clocks.
    task automatic inject();
        if (intf.rst !== 1'b1)
        begin
            InjSeen = InjToggle;
            InjOff  = -1;
        end
        else if ((InjToggle != InjSeen) && (Phase == 0))
        begin
            InjSeen = InjToggle;
            InjOff  = 0;
        end
        else if (InjOff >= 0)
        begin
            InjOff++;
            if (InjOff >= train_end(InjKind))
            begin
                InjOff = -1;
            end
        end
        TrainRef = 1'b0;
        if (InjOff >= 0)
        begin
            // Sends the commands and write data of the selected kind.
            case (InjKind)
                1:
                begin
                    drive_command(0, ACT_CA1, ACT_CA2);
                    drive_command(COL_AT, RD_CA1, 14'h0000);
                end
                2:
                begin
                    drive_command(0, ACT_CA1, ACT_CA2);
                    drive_command(COL_AT, WR_CA1, 14'h0000);
                    if ((InjOff >= WR_DATA) && (InjOff < (WR_DATA + 8)))
                    begin
                        LinkWrEn   = 1'b1;
                        LinkWrMask = 4'h0;
                        LinkWrData = 32'h0000_0000;
                    end
                end
                3: drive_command(0, MRW_CA1, MRW_CA2);
                default:
                begin
                    if (InjOff < 2)
                    begin
                        LinkCsN  = InjOff != 0;
                        LinkCa   = REF_CA;
                        TrainRef = InjOff == 0;
                    end
                end
            endcase
        end
    endtask:inject

    // Gathers four device clocks of read data into one word and gives it a release time.
    task automatic collect_read();
        if (intf.rst !== 1'b1)
        begin
            Fill       = 0;
            SecondWord = 1'b0;
        end
        else if ((InjKind == 1) && (InjOff >= RD_DATA) && (InjOff < (RD_DATA + 8)))
        begin
            Fill = 0;
        end
        else if (RdValid === 1'b1)
        begin
            Word[32*Fill +: 32] = RdData;
            Fill++;
            if (Fill == 4)
            begin
                Fill = 0;
                if (!SecondWord)
                begin
                    Delay = intf.RdDelay;
                    if (intf.RdDelayRandom)
                    begin
                        Delay = $urandom_range(intf.RdDelay, 0);
                    end
                end
                SecondWord = !SecondWord;
                DataQ.push_back(Word);
                DueQ.push_back(Cyc + Delay);
            end
        end
    endtask:collect_read

    // Serializes the captured cycle to the device, one device clock per falling edge.
    always @(negedge Ck)
    begin
        collect_read();
        if (CapToggle != SeenToggle)
        begin
            SeenToggle = CapToggle;
            Phase      = 0;
            load_cycle();
        end
        else if (Phase < 3)
        begin
            Phase++;
        end
        LinkResetN = CapResetN;
        if ((CapResetN === 1'b1) && (PrevResetN === 1'b0) && (Phase < RiseDelay))
        begin
            LinkResetN = 1'b0;
        end
        LinkCsN = CapCsN[Phase];
        LinkCa  = CapCa[Phase];
        {LinkWrEn, LinkWrMask, LinkWrData} = Slot[Head];
        Slot[Head] = '0;
        Head       = (Head + 1) % 16;
        inject();
    end

    // Returns the read words in order and answers the training handshake.
    always @(posedge intf.DfiClk or negedge intf.rst)
    begin
        if (intf.rst !== 1'b1)
        begin
            intf.DfiRdValid <= 1'b0;
            intf.TrainDone  <= 1'b0;
            DataQ.delete();
            DueQ.delete();
            TrainCnt  = 0;
            TrainSent = 1'b0;
            PopSecond = 1'b0;
            GapLeft   = 0;
        end
        else
        begin
            Cyc++;
            intf.DfiRdValid <= 1'b0;
            if (GapLeft > 0)
            begin
                GapLeft--;
            end
            else if ((DueQ.size() > 0) && (DueQ[0] <= Cyc))
            begin
                intf.DfiRdValid <= 1'b1;
                intf.DfiRdData  <= DataQ.pop_front();
                void'(DueQ.pop_front());
                PopSecond = !PopSecond;
                if (PopSecond)
                begin
                    GapLeft = intf.RdWordGap;
                end
            end
            if (intf.TrainReq === 1'b1)
            begin
                Stage = intf.TrainStage;
            end
            if ((intf.TrainReq === 1'b1) && (intf.TrainDone !== 1'b1))
            begin
                TrainCnt++;
                if (TrainSent)
                begin
                    TrainWait--;
                    if (TrainWait == 0)
                    begin
                        intf.TrainDone <= 1'b1;
                        TrainCnt  = 0;
                        TrainSent = 1'b0;
                    end
                end
                else if (!intf.TrainHang[Stage] && (TrainCnt >= intf.TrainDelay[Stage]))
                begin
                    if (!Stage || (intf.TrainLast == 0))
                    begin
                        intf.TrainDone <= 1'b1;
                        TrainCnt = 0;
                    end
                    else if (TrainCnt >= TRAIN_MIN)
                    begin
                        InjKind   = intf.TrainLast;
                        InjToggle <= !InjToggle;
                        TrainSent = 1'b1;
                        TrainWait = (train_end(intf.TrainLast) + 3) / 4 - 1;
                    end
                end
            end
            else if ((intf.TrainReq === 1'b0) && (intf.TrainDone === 1'b1))
            begin
                TrainSent = 1'b0;
                TrainCnt++;
                if (TrainCnt >= intf.TrainFall[Stage])
                begin
                    intf.TrainDone <= 1'b0;
                    TrainCnt = 0;
                end
            end
            else
            begin
                TrainCnt  = 0;
                TrainSent = 1'b0;
            end
        end
    end

endmodule

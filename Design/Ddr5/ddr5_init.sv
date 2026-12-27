import ddr5_pkg::*;

// Instantiated in ddr5_ctrl.
module ddr5_init
(
    input  logic       DfiClk,
    input  logic       DfiRst,

    input  logic       Start,
    input  logic       OpenAck,
    input  timing_t    Timing,

    output cmd_t       InitCmd,
    output logic       DevResetN,
    output logic       DevCsLow,
    output logic       TrainReq,
    output logic       TrainStage,
    input  logic       TrainDone,
    output logic       FirstRef,
    output logic       Open,
    output logic [3:0] StateGray
);

    typedef enum logic [3:0] {
        WaitStart    = 4'd0,
        ResetLow     = 4'd1,
        CsLow        = 4'd2,
        ResetExit    = 4'd3,
        DllSetup     = 4'd4,
        ZqSetup      = 4'd5,
        TrainFirst   = 4'd6,
        ModeWrite    = 4'd7,
        DllLock      = 4'd8,
        TrainSecond  = 4'd9,
        FirstRefresh = 4'd10,
        Ready        = 4'd11
    } state_t;

    state_t      State;
    state_t      NextState;
    logic [2:0]  Step;
    logic [2:0]  NextStep;
    logic [21:0] Timer;
    logic        TimerLoad;
    logic [21:0] TimerValue;
    logic        TimerDone;
    logic [9:0]  DllTimer;
    logic        DllLoad;
    logic        DllDone;
    cmd_t        NextCmd;
    logic        NextDevResetN;
    logic        NextDevCsLow;
    logic        NextTrainReq;
    logic        NextTrainStage;
    logic        NextOpen;
    logic        StartSynced;
    logic        OpenAckSynced;
    logic        unused_bits;

    ddr5_sync #(.WIDTH(1)) StartSync
    (
        .Clk(DfiClk),
        .Rst(DfiRst),
        .In(Start),
        .Out(StartSynced)
    );

    ddr5_sync #(.WIDTH(1)) OpenAckSync
    (
        .Clk(DfiClk),
        .Rst(DfiRst),
        .In(OpenAck),
        .Out(OpenAckSynced)
    );

    // Marks the timing fields of other modules as unused.
    always_comb
    begin
        unused_bits = |{Timing.TRcd, Timing.TRc, Timing.TRdA, Timing.TWrA, Timing.TWtrL, Timing.TWtrS, Timing.TRefi};
    end

    // Selects the next step of the sequence, its command and the time until the step after it.
    always_comb
    begin
        TimerDone      = Timer[21];
        DllDone        = DllTimer[9];
        NextState      = State;
        NextStep       = Step;
        NextCmd        = '0;
        TimerLoad      = 1'b0;
        TimerValue     = '0;
        DllLoad        = 1'b0;
        NextDevResetN  = DevResetN;
        NextDevCsLow   = DevCsLow;
        NextTrainReq   = TrainReq;
        NextTrainStage = TrainStage;
        NextOpen       = Open;

        // Runs the work of the present state; a time of N clocks is loaded as N - 2 and ends when the timer is negative.
        case (State)
            WaitStart:
            begin
                if (StartSynced)
                begin
                    NextState  = ResetLow;
                    TimerLoad  = 1'b1;
                    TimerValue = 22'(Timing.TInit1) - 22'd2;
                end
            end
            ResetLow:
            begin
                if (TimerDone)
                begin
                    NextState     = CsLow;
                    NextDevResetN = 1'b1;
                    TimerLoad     = 1'b1;
                    TimerValue    = 22'(Timing.TInit3) - 22'd2;
                end
            end
            CsLow:
            begin
                if (TimerDone)
                begin
                    NextState    = ResetExit;
                    NextStep     = 3'd0;
                    NextDevCsLow = 1'b0;
                    TimerLoad    = 1'b1;
                    TimerValue   = 22'(Timing.TInit4) - 22'd2;
                end
            end
            ResetExit:
            begin
                if (TimerDone && (Step == 3'd0))
                begin
                    NextStep    = 3'd1;
                    NextCmd.Cmd = CMD_NOP;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TXpr) - 22'd1;
                end
                else if (TimerDone)
                begin
                    NextState   = DllSetup;
                    NextStep    = 3'd0;
                    NextCmd.Cmd = CMD_MPC;
                    NextCmd.Op  = 8'h80;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TMrd) - 22'd2;
                end
            end
            DllSetup:
            begin
                if (TimerDone && (Step == 3'd0))
                begin
                    NextStep    = 3'd1;
                    NextCmd.Cmd = CMD_MPC;
                    NextCmd.Op  = 8'h02;
                    DllLoad     = 1'b1;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TMrd) - 22'd2;
                end
                else if (TimerDone)
                begin
                    NextState   = ZqSetup;
                    NextStep    = 3'd0;
                    NextCmd.Cmd = CMD_MPC;
                    NextCmd.Op  = 8'h05;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TZqCal) - 22'd2;
                end
            end
            ZqSetup:
            begin
                if (TimerDone && (Step == 3'd0))
                begin
                    NextStep    = 3'd1;
                    NextCmd.Cmd = CMD_MPC;
                    NextCmd.Op  = 8'h04;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TZqLat);
                end
                else if (TimerDone && !TrainDone)
                begin
                    NextState      = TrainFirst;
                    NextTrainReq   = 1'b1;
                    NextTrainStage = 1'b0;
                end
            end
            TrainFirst:
            begin
                if (TrainReq)
                begin
                    if (TrainDone)
                    begin
                        NextTrainReq = 1'b0;
                    end
                end
                else if (!TrainDone)
                begin
                    NextState      = ModeWrite;
                    NextStep       = 3'd0;
                    NextCmd.Cmd    = CMD_MRW;
                    NextCmd.MrAddr = 8'd0;
                    NextCmd.Op     = 8'h08;
                    TimerLoad      = 1'b1;
                    TimerValue     = 22'(Timing.TMrw) - 22'd2;
                end
            end
            ModeWrite:
            begin
                if (TimerDone)
                begin
                    NextStep   = Step + 3'd1;
                    TimerLoad  = 1'b1;
                    TimerValue = 22'(Timing.TMrw) - 22'd2;
                    // Selects the mode register write that follows the last one sent.
                    case (Step)
                        3'd0:
                        begin
                            NextCmd.Cmd    = CMD_MRW;
                            NextCmd.MrAddr = 8'd4;
                            NextCmd.Op     = 8'h00;
                        end
                        3'd1:
                        begin
                            NextCmd.Cmd    = CMD_MRW;
                            NextCmd.MrAddr = 8'd5;
                            NextCmd.Op     = 8'h20;
                        end
                        3'd2:
                        begin
                            NextCmd.Cmd    = CMD_MRW;
                            NextCmd.MrAddr = 8'd6;
                            NextCmd.Op     = 8'h00;
                        end
                        3'd3:
                        begin
                            NextCmd.Cmd    = CMD_MRW;
                            NextCmd.MrAddr = 8'd8;
                            NextCmd.Op     = 8'h08;
                            TimerValue     = 22'(Timing.TMrd) - 22'd1;
                        end
                        default:
                        begin
                            NextState = DllLock;
                            TimerLoad = 1'b0;
                        end
                    endcase
                end
            end
            DllLock:
            begin
                if (DllDone && !TrainDone)
                begin
                    NextState      = TrainSecond;
                    NextTrainReq   = 1'b1;
                    NextTrainStage = 1'b1;
                end
            end
            TrainSecond:
            begin
                if (TrainReq)
                begin
                    if (TrainDone)
                    begin
                        NextTrainReq = 1'b0;
                    end
                end
                else if (!TrainDone)
                begin
                    NextState   = FirstRefresh;
                    NextCmd.Cmd = CMD_REF;
                    TimerLoad   = 1'b1;
                    TimerValue  = 22'(Timing.TRfc1) - 22'd2;
                end
            end
            FirstRefresh:
            begin
                if (TimerDone)
                begin
                    NextOpen = 1'b1;
                end
                if (Open && OpenAckSynced)
                begin
                    NextState = Ready;
                end
            end
            default:
            begin
                NextState = State;
            end
        endcase
    end

    // Registers the state, its Gray code and every output.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            State      <= WaitStart;
            StateGray  <= '0;
            Step       <= '0;
            InitCmd    <= '0;
            DevResetN  <= 1'b0;
            DevCsLow   <= 1'b1;
            TrainReq   <= 1'b0;
            TrainStage <= 1'b0;
            FirstRef   <= 1'b0;
            Open       <= 1'b0;
        end
        else
        begin
            State      <= NextState;
            StateGray  <= NextState ^ (NextState >> 1);
            Step       <= NextStep;
            InitCmd    <= NextCmd;
            DevResetN  <= NextDevResetN;
            DevCsLow   <= NextDevCsLow;
            TrainReq   <= NextTrainReq;
            TrainStage <= NextTrainStage;
            FirstRef   <= (NextCmd.Cmd == CMD_REF);
            Open       <= NextOpen;
        end
    end

    // Counts down the time of the present step and the DLL lock time, each until it is negative.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            Timer    <= '1;
            DllTimer <= '1;
        end
        else
        begin
            if (TimerLoad)
            begin
                Timer <= TimerValue;
            end
            else if (!TimerDone)
            begin
                Timer <= Timer - 22'd1;
            end
            if (DllLoad)
            begin
                DllTimer <= 10'(Timing.TDllk);
            end
            else if (!DllDone)
            begin
                DllTimer <= DllTimer - 10'd1;
            end
        end
    end

endmodule

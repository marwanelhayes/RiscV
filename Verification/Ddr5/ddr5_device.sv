import uvm_pkg::*;
import ddr5_tb_pkg::*;

// Instantiated in ddr5_phy as Device.
module ddr5_device
(
    input  logic        Ck,
    input  logic        ResetN,
    input  logic        CsN,
    input  logic [13:0] Ca,
    input  logic        WrEn,
    input  logic [31:0] WrData,
    input  logic [3:0]  WrMask,
    input  logic        ShortInit,
    input  logic        TrainRef,

    output logic        RdValid,
    output logic [31:0] RdData
);

    timeunit 1ns;
    timeprecision 1ps;

    localparam longint N_RCD       = ddr5_nck(64'd16_250);
    localparam longint N_RP        = ddr5_nck(64'd16_250);
    localparam longint N_RAS       = ddr5_nck(64'd32_000);
    localparam longint N_RC        = ddr5_nck(64'd48_250, ddr5_nck(64'd32_000) + ddr5_nck(64'd16_250));
    localparam longint N_RTP       = ddr5_nck(64'd7_500, 12);
    localparam longint N_WR        = ddr5_nck(64'd30_000);
    localparam longint N_BURST     = 8;
    localparam longint N_CCD       = ddr5_nck(64'd5_000, 8);
    localparam longint N_CCD_WR    = ddr5_nck(64'd20_000, 32);
    localparam longint N_CCD_WR2   = ddr5_nck(64'd10_000, 16);
    localparam longint N_CCD_WR_S  = ddr5_nck(64'd0, 8);
    localparam longint N_RTW_ADD   = N_BURST + 2 + 1 + 1 + 2;
    localparam longint N_WTR_L     = ddr5_nck(64'd10_000, 16);
    localparam longint N_WTR_S     = ddr5_nck(64'd2_500, 4);
    localparam longint N_RRD_L     = ddr5_nck(64'd5_000, 8);
    localparam longint N_RRD_S     = ddr5_nck(64'd0, 8);
    localparam longint N_FAW       = ddr5_nck(64'd25_000, 40);
    localparam longint N_RFC       = ddr5_nck(64'd295_000);
    localparam longint N_REFI      = ddr5_nck_max(64'd3_900_000);
    localparam longint N_REFI_MAX  = ddr5_nck_max(64'd19_500_000);
    localparam longint N_MRW       = ddr5_nck(64'd5_000, 8);
    localparam longint N_MRD       = ddr5_nck(64'd14_000, 16);
    localparam longint N_MPC       = ddr5_nck(64'd14_000, 16);
    localparam longint N_MPC_CS    = ddr5_nck(64'd0, 4);
    localparam longint N_MPC_CSMAX = 8;
    localparam longint N_MPC_SH    = ddr5_nck(64'd0, 3);
    localparam longint N_ZQCAL     = ddr5_nck(64'd1_000_000);
    localparam longint N_ZQLAT     = ddr5_nck(64'd30_000, 8);
    localparam longint N_DLLK      = ddr5_nck(64'd0, 1024);
    localparam longint N_INIT1     = ddr5_nck(64'd200_000_000);
    localparam longint N_INIT2     = ddr5_nck(64'd10_000);
    localparam longint N_INIT3     = ddr5_nck(64'd4_000_000_000);
    localparam longint N_INIT4     = ddr5_nck(64'd2_000_000);
    localparam longint N_INIT5     = ddr5_nck(64'd0, 3);
    localparam longint N_XPR       = ddr5_nck(64'd295_000);
    localparam longint N_PW        = ddr5_nck(64'd1_000_000);
    localparam longint N_CKSRX     = ddr5_nck(64'd3_500, 8);
    localparam longint NEVER       = -(64'sd1 <<< 40);

    typedef enum {StOff, StReset, StInit3, StInit4, StNop, StRun} state_t;
    typedef enum {CauseRas, CauseRd, CauseWr} cause_t;

    state_t       St = StOff;
    bit           FirstReset = 1'b1;
    longint       Now;
    realtime      LastEdge;
    longint       CkStable;
    longint       LowStart;
    longint       RiseAt;
    longint       HighAt;
    longint       XprAt;
    longint       NopCnt;
    longint       CsLowRun;
    longint       CaRun;
    logic [13:0]  PrevCa;

    bit           Pend;
    longint       PendAt;
    ddr5_cmd_t    PendCmd;
    logic [13:0]  Ca1;
    bit           MpcActive;
    logic [13:0]  MpcCa;
    longint       MpcLen;
    longint       MpcSetup;
    longint       HoldLeft;

    longint       CmdT;
    bit           CmdTwo;
    string        Err;

    bit           Open [16];
    logic [15:0]  Row [16];
    ddr5_mark_t   ActM [16];
    ddr5_mark_t   PreM [16];
    ddr5_mark_t   WrOpenM [16];
    cause_t       Cause [16];
    ddr5_mark_t   ActGrpM [4];
    ddr5_mark_t   WrGrpM [4];
    ddr5_mark_t   FawQ [$];
    ddr5_mark_t   RdM;
    ddr5_mark_t   MrwM;
    ddr5_mark_t   MpcM;
    ddr5_mark_t   RefM;
    ddr5_mark_t   DllM;
    ddr5_mark_t   ZqStartM;
    ddr5_mark_t   ZqLatchM;

    logic [7:0]   Mr0;
    logic [7:0]   Mr5;
    logic [7:0]   Mr6;
    bit           Mr0Written;
    bit           Mr13Set;
    bit           DllSet;
    bit           ZqStarted;
    bit           ZqLatched;

    bit           RefSeen;
    longint       NextDue;
    int           Owed;
    longint       RefQ [$];

    logic [255:0] Mem [logic [25:0]];
    bit           ExpEn [256];
    bit           ExpPart [256];
    logic [25:0]  ExpKey [256];
    int           ExpBeat [256];
    bit           OutEn [256];
    logic [31:0]  OutData [256];

    // Reports one broken rule under its checker name.
    function automatic void fail(string name);
        uvm_report_error({"DDR5_", name}, $sformatf("device rule broken at device clock %0d", Now));
    endfunction:fail

    // Keeps the first broken rule of the current command.
    function automatic void note(bit bad, string name);
        if (bad && (Err == ""))
        begin
            Err = name;
        end
    endfunction:note

    // Reports the kept rule of the current command.
    function automatic void report_note();
        if (Err != "")
        begin
            fail(Err);
        end
        Err = "";
    endfunction:report_note

    // Returns the device clocks from an earlier command to the current one.
    function automatic longint since(ddr5_mark_t m);
        return ddr5_gap(m, CmdT, CmdTwo);
    endfunction:since

    // Returns the programmed CAS latency.
    function automatic longint cas_latency();
        return 22 + 2 * Mr0[7:2];
    endfunction:cas_latency

    // Returns the programmed CAS write latency.
    function automatic longint write_latency();
        return cas_latency() - 2;
    endfunction:write_latency

    // Returns the write recovery clocks of MR6.
    function automatic longint mode_wr();
        longint n;
        n = 48 + 6 * Mr6[3:0];
        if (n < N_WR)
        begin
            n = N_WR;
        end
        return n;
    endfunction:mode_wr

    // Returns the read to precharge clocks of MR6.
    function automatic longint mode_rtp();
        longint n;
        // Decodes the MR6 read to precharge field.
        case (Mr6[7:4])
            4'd0:    n = 12;
            4'd1:    n = 14;
            default: n = 15;
        endcase
        if (n < N_RTP)
        begin
            n = N_RTP;
        end
        return n;
    endfunction:mode_rtp

    // Returns the mark of a command that ends the given number of clocks after another one.
    function automatic ddr5_mark_t make_mark(longint t, longint second);
        ddr5_mark_t m;
        m.R2 = t;
        m.R1 = t + second;
        return m;
    endfunction:make_mark

    // Puts banks, mode registers and schedules in their reset state, and keeps the memory.
    function automatic void clear_state();
        ddr5_mark_t never_m;
        never_m = make_mark(NEVER, 0);
        for (int b = 0; b < 16; b++)
        begin
            Open[b]    = 1'b0;
            ActM[b]    = never_m;
            PreM[b]    = never_m;
            WrOpenM[b] = never_m;
            Cause[b]   = CauseRas;
        end
        for (int g = 0; g < 4; g++)
        begin
            ActGrpM[g] = never_m;
            WrGrpM[g]  = never_m;
        end
        for (int i = 0; i < 256; i++)
        begin
            ExpEn[i] = 1'b0;
            OutEn[i] = 1'b0;
        end
        FawQ.delete();
        RefQ.delete();
        RdM        = never_m;
        MrwM       = never_m;
        MpcM       = never_m;
        RefM       = never_m;
        DllM       = never_m;
        ZqStartM   = never_m;
        ZqLatchM   = never_m;
        Mr0        = 8'h00;
        Mr5        = 8'h00;
        Mr6        = 8'h00;
        Mr0Written = 1'b0;
        Mr13Set    = 1'b0;
        DllSet     = 1'b0;
        ZqStarted  = 1'b0;
        ZqLatched  = 1'b0;
        RefSeen    = 1'b0;
        Owed       = 0;
        Pend       = 1'b0;
        MpcActive  = 1'b0;
        HoldLeft   = 0;
        XprAt      = NEVER;
        Err        = "";
    endfunction:clear_state

    // Checks the times that every valid command must meet.
    function automatic void check_common(ddr5_cmd_t cmd);
        note((CmdT - XprAt) < N_XPR, "TXPR");
        note(since(ZqLatchM) < N_ZQLAT, "TZQLAT");
        note(since(RefM) < N_RFC, "TRFC1");
        if (cmd == DDR5_MRW)
        begin
            note(since(MrwM) < N_MRW, "TMRW");
        end
        else
        begin
            note(since(MrwM) < N_MRD, "TMRD");
        end
        note(since(MpcM) < N_MPC, "TMPC_DELAY");
    endfunction:check_common

    // Checks that the precharge of one closed bank has ended.
    function automatic void check_precharged(int b);
        if (since(PreM[b]) < N_RP)
        begin
            // Names the rule after what started the precharge.
            case (Cause[b])
                CauseRd: note(1'b1, "TRTP_ACT");
                CauseWr: note(1'b1, "TWR_ACT");
                default: note(1'b1, "TRP");
            endcase
        end
    endfunction:check_precharged

    // Checks that all banks are idle.
    function automatic void check_all_idle(string open_name);
        for (int b = 0; b < 16; b++)
        begin
            note(Open[b], open_name);
        end
        for (int b = 0; b < 16; b++)
        begin
            check_precharged(b);
        end
    endfunction:check_all_idle

    // Opens a row and checks the bank and activate times.
    function automatic void do_act(logic [13:0] ca2);
        int b;
        int g;
        b = int'(Ca1[9:6]);
        g = int'(Ca1[9:8]);
        note(!(ZqLatched && Mr0Written), "ACCESS_BEFORE_READY");
        check_common(DDR5_ACT);
        note(Open[b], "ACT_OPEN_BANK");
        note(since(ActM[b]) < N_RC, "TRC");
        check_precharged(b);
        for (int i = 0; i < 4; i++)
        begin
            if (i == g)
            begin
                note(since(ActGrpM[i]) < N_RRD_L, "TRRD_L");
            end
            else
            begin
                note(since(ActGrpM[i]) < N_RRD_S, "TRRD_S");
            end
        end
        if (FawQ.size() == 4)
        begin
            note(since(FawQ[0]) < N_FAW, "TFAW");
        end
        report_note();
        Open[b]    = 1'b1;
        Row[b]     = {ca2[11:0], Ca1[5:2]};
        ActM[b]    = make_mark(CmdT, 2);
        ActGrpM[g] = ActM[b];
        WrOpenM[b] = make_mark(NEVER, 0);
        FawQ.push_back(ActM[b]);
        if (FawQ.size() > 4)
        begin
            void'(FawQ.pop_front());
        end
    endfunction:do_act

    // Starts the auto-precharge of a bank at the latest of its three limits.
    function automatic void auto_precharge(int b, bit is_read);
        longint start;
        longint limit;
        if (is_read)
        begin
            start    = CmdT + mode_rtp();
            Cause[b] = CauseRd;
            limit    = WrOpenM[b].R2 + write_latency() + N_BURST + mode_wr();
            if (limit > start)
            begin
                start    = limit;
                Cause[b] = CauseWr;
            end
        end
        else
        begin
            start    = CmdT + write_latency() + N_BURST + mode_wr();
            Cause[b] = CauseWr;
        end
        limit = ActM[b].R2 + N_RAS;
        if (limit >= start)
        begin
            start    = limit;
            Cause[b] = CauseRas;
        end
        PreM[b] = make_mark(start, 2);
        Open[b] = 1'b0;
    endfunction:auto_precharge

    // Checks a READ and schedules its data.
    function automatic void do_read(logic [13:0] ca2);
        int           b;
        int           g;
        int           idx;
        logic [2:0]   chunk;
        logic [25:0]  key;
        logic [255:0] blk;
        b = int'(Ca1[9:6]);
        g = int'(Ca1[9:8]);
        note(!(ZqLatched && Mr0Written), "ACCESS_BEFORE_READY");
        check_common(DDR5_RD);
        note(!Open[b], "RD_CLOSED_BANK");
        note(since(DllM) < N_DLLK, "TDLLK");
        note(since(ActM[b]) < N_RCD, "TRCD");
        note(since(RdM) < N_CCD, "TCCD_RR");
        for (int i = 0; i < 4; i++)
        begin
            if (i == g)
            begin
                note(since(WrGrpM[i]) < (write_latency() + N_BURST + N_WTR_L), "TWTR_L");
            end
            else
            begin
                note(since(WrGrpM[i]) < (write_latency() + N_BURST + N_WTR_S), "TWTR_S");
            end
        end
        if (!ca2[10])
        begin
            note(since(WrOpenM[b]) < (write_latency() + N_BURST + mode_wr() - mode_rtp()), "TCCD_WTRA");
        end
        report_note();
        RdM = make_mark(CmdT, 2);
        if (!Open[b])
        begin
            return;
        end
        key = {Row[b], Ca1[7:6], ca2[7:2], Ca1[9:8]};
        blk = 'x;
        if (Mem.exists(key))
        begin
            blk = Mem[key];
        end
        for (int j = 0; j < 8; j++)
        begin
            idx          = int'((Now + cas_latency() + j) % 256);
            chunk        = 3'(j) ^ {ca2[1], ca2[0], 1'b0};
            OutEn[idx]   = 1'b1;
            OutData[idx] = blk[32*chunk +: 32];
        end
        if (!ca2[10])
        begin
            auto_precharge(b, 1'b1);
        end
    endfunction:do_read

    // Checks a WRITE and schedules the clocks of its data.
    function automatic void do_write(logic [13:0] ca2);
        int b;
        int g;
        int idx;
        bit full;
        b    = int'(Ca1[9:6]);
        g    = int'(Ca1[9:8]);
        full = ca2[11];
        note(!(ZqLatched && Mr0Written), "ACCESS_BEFORE_READY");
        check_common(DDR5_WR);
        note(!Open[b], "WR_WRONG_ROW");
        note(since(DllM) < N_DLLK, "TDLLK");
        note(since(ActM[b]) < N_RCD, "TRCD");
        note(since(RdM) < (cas_latency() - write_latency() + N_RTW_ADD), "TRTW");
        for (int i = 0; i < 4; i++)
        begin
            if (i != g)
            begin
                note(since(WrGrpM[i]) < N_CCD_WR_S, "TCCD_WW_OTHER");
            end
            else if (full)
            begin
                note(since(WrGrpM[i]) < N_CCD_WR2, "TCCD_WW_FULL");
            end
            else
            begin
                note(since(WrGrpM[i]) < N_CCD_WR, "TCCD_WW_PARTIAL");
            end
        end
        report_note();
        WrGrpM[g] = make_mark(CmdT, 2);
        if (!Open[b])
        begin
            return;
        end
        for (int j = 0; j < 8; j++)
        begin
            idx          = int'((Now + write_latency() + j) % 256);
            ExpEn[idx]   = 1'b1;
            ExpPart[idx] = !full;
            ExpKey[idx]  = {Row[b], Ca1[7:6], ca2[7:2], Ca1[9:8]};
            ExpBeat[idx] = j;
        end
        if (ca2[10])
        begin
            WrOpenM[b] = WrGrpM[g];
        end
        else
        begin
            auto_precharge(b, 1'b0);
        end
    endfunction:do_write

    // Checks a mode register write and applies it unless CW is high.
    function automatic void do_mrw(logic [13:0] ca2);
        check_common(DDR5_MRW);
        check_all_idle("MRW_OPEN_BANK");
        report_note();
        MrwM = make_mark(CmdT, 2);
        if (!ca2[10])
        begin
            // Stores the mode registers that change the behaviour of this model.
            case (Ca1[12:5])
                8'd0:
                begin
                    Mr0        = ca2[7:0];
                    Mr0Written = 1'b1;
                end
                8'd5: Mr5 = ca2[7:0];
                8'd6: Mr6 = ca2[7:0];
                default: ;
            endcase
        end
    endfunction:do_mrw

    // Checks a REFRESH and updates the refresh debt.
    function automatic void do_ref();
        CmdT   = Now;
        CmdTwo = 1'b0;
        note(!(ZqLatched && Mr0Written), "ACCESS_BEFORE_READY");
        check_common(DDR5_REF);
        check_all_idle("REF_OPEN_BANK");
        note(since(DllM) < N_RFC, "TRFC_AFTER_DLL");
        note(RefSeen && ((Now - RefM.R1) > N_REFI_MAX), "TREF_POSTPONED");
        if (RefQ.size() == 5)
        begin
            note((Now - RefQ[0]) < N_REFI, "TREF_WINDOW");
        end
        report_note();
        RefM = make_mark(Now, 0);
        RefQ.push_back(Now);
        if (RefQ.size() > 5)
        begin
            void'(RefQ.pop_front());
        end
        if (!RefSeen)
        begin
            if (!TrainRef)
            begin
                RefSeen = 1'b1;
                NextDue = Now + N_REFI;
            end
        end
        else if (Owed > 0)
        begin
            Owed--;
        end
    endfunction:do_ref

    // Checks a multi purpose command, timed from its last selected clock, and applies it.
    function automatic void do_mpc();
        logic [7:0] op;
        op     = MpcCa[12:5];
        CmdT   = Now - 1;
        CmdTwo = 1'b0;
        note(!(op inside {8'h02, 8'h04, 8'h05, 8'h80}), "MPC_RESERVED");
        check_common(DDR5_MPC);
        if (op inside {8'h02, 8'h04, 8'h05})
        begin
            check_all_idle("MPC_OPEN_BANK");
        end
        note((op == 8'h02) && !Mr13Set, "MPC_ORDER");
        note((op == 8'h05) && !DllSet, "MPC_ORDER");
        note((op == 8'h04) && !ZqStarted, "MPC_ORDER");
        if (op == 8'h04)
        begin
            note(since(ZqStartM) < N_ZQCAL, "TZQCAL");
        end
        report_note();
        MpcM = make_mark(CmdT, 0);
        // Applies the function of the opcode.
        case (op)
            8'h80: Mr13Set = 1'b1;
            8'h02:
            begin
                DllSet = 1'b1;
                DllM   = MpcM;
            end
            8'h05:
            begin
                ZqStarted = 1'b1;
                ZqStartM  = MpcM;
            end
            8'h04:
            begin
                ZqLatched = 1'b1;
                ZqLatchM  = MpcM;
            end
            default: ;
        endcase
    endfunction:do_mpc

    // Decodes the first selected clock of a command.
    function automatic void start_command();
        ddr5_cmd_t cmd;
        cmd = ddr5_decode(Ca);
        if (ddr5_is_pre(Ca))
        begin
            for (int b = 0; b < 16; b++)
            begin
                if (Open[b] && ((Ca[4] == 1'b0) || (b == int'(Ca[9:6]))))
                begin
                    Open[b]  = 1'b0;
                    Cause[b] = CauseRas;
                    PreM[b]  = make_mark(Now, 0);
                end
            end
            return;
        end
        // Starts the handling of the decoded command.
        case (cmd)
            DDR5_ACT, DDR5_RD, DDR5_WR, DDR5_MRW:
            begin
                Pend    = 1'b1;
                PendAt  = Now;
                PendCmd = cmd;
                Ca1     = Ca;
            end
            DDR5_REF: do_ref();
            DDR5_MPC:
            begin
                MpcActive = 1'b1;
                MpcCa     = Ca;
                MpcLen    = 1;
                MpcSetup  = 0;
                if (Ca === PrevCa)
                begin
                    MpcSetup = CaRun;
                end
            end
            DDR5_NOP:
            begin
                CmdT   = Now;
                CmdTwo = 1'b0;
                check_common(DDR5_NOP);
                report_note();
            end
            default: fail("ILLEGAL_COMMAND");
        endcase
    endfunction:start_command

    // Handles one device clock after the reset exit.
    function automatic void command_clock();
        if (MpcActive && (CsN !== 1'b0))
        begin
            MpcActive = 1'b0;
            if (MpcLen < N_MPC_CS)
            begin
                fail("TMPC_CS_SHORT");
            end
            if (MpcLen > N_MPC_CSMAX)
            begin
                fail("TMPC_CS_LONG");
            end
            if (MpcSetup < N_MPC_SH)
            begin
                fail("TMPC_SETUP");
            end
            HoldLeft = N_MPC_SH;
            do_mpc();
        end
        if (HoldLeft > 0)
        begin
            if (Ca !== MpcCa)
            begin
                fail("TMPC_HOLD");
                HoldLeft = 0;
            end
            else
            begin
                HoldLeft--;
            end
        end
        if (Pend && (Now == (PendAt + 2)))
        begin
            Pend   = 1'b0;
            CmdT   = PendAt;
            CmdTwo = 1'b1;
            if (CsN === 1'b0)
            begin
                fail("CS_SECOND_HALF");
            end
            else
            begin
                // Executes the two-cycle command with its second half.
                case (PendCmd)
                    DDR5_ACT: do_act(Ca);
                    DDR5_RD:  do_read(Ca);
                    DDR5_WR:  do_write(Ca);
                    default:  do_mrw(Ca);
                endcase
            end
        end
        else if (CsN === 1'b0)
        begin
            if (MpcActive)
            begin
                MpcLen++;
            end
            else if (CsLowRun > 0)
            begin
                fail("CS_CONSECUTIVE");
            end
            else
            begin
                start_command();
            end
        end
    endfunction:command_clock

    // Follows the initialization states of one device clock with RESET_n high.
    function automatic void running_clock();
        if (St == StReset)
        begin
            if (FirstReset)
            begin
                if (!ShortInit && ((Now - LowStart) < N_INIT1))
                begin
                    fail("TINIT1");
                end
            end
            else if ((Now - LowStart) < N_PW)
            begin
                fail("TPW_RESET");
            end
            if (CsLowRun < N_INIT2)
            begin
                fail("TINIT2");
            end
            FirstReset = 1'b0;
            RiseAt     = Now;
            St         = StInit3;
        end
        if ((St == StInit3) && (CsN === 1'b1))
        begin
            if (!ShortInit && ((Now - RiseAt) < N_INIT3))
            begin
                fail("TINIT3");
            end
            HighAt = Now;
            St     = StInit4;
        end
        if ((St == StInit4) && (CsN === 1'b0))
        begin
            if ((Now - HighAt) < N_INIT4)
            begin
                fail("TINIT4");
            end
            if (CkStable < N_CKSRX)
            begin
                fail("TCKSRX");
            end
            NopCnt = 0;
            St     = StNop;
        end
        if (St == StNop)
        begin
            if (CsN === 1'b0)
            begin
                if (Ca[4:0] !== 5'b11111)
                begin
                    fail("ILLEGAL_COMMAND");
                end
                NopCnt++;
            end
            else
            begin
                if (NopCnt < N_INIT5)
                begin
                    fail("TINIT5");
                end
                XprAt = Now;
                St    = StRun;
            end
        end
        else if (St == StRun)
        begin
            command_clock();
        end
    endfunction:running_clock

    // Stores write data, checks its position and drives read data.
    task automatic data_clock();
        int           idx;
        int           j;
        logic [255:0] blk;
        idx = int'(Now % 256);
        if (ResetN === 1'b1)
        begin
            if ((WrEn === 1'b1) != ExpEn[idx])
            begin
                fail("WR_DATA_POSITION");
            end
            else if (ExpEn[idx])
            begin
                if (ExpPart[idx])
                begin
                    if (!Mr5[5])
                    begin
                        fail("WRP_WITH_MASK");
                    end
                end
                else if (WrMask !== 4'hF)
                begin
                    fail("WRP_WITH_MASK");
                end
                blk = 'x;
                if (Mem.exists(ExpKey[idx]))
                begin
                    blk = Mem[ExpKey[idx]];
                end
                j = ExpBeat[idx];
                for (int i = 0; i < 4; i++)
                begin
                    if (WrMask[i] || !Mr5[5])
                    begin
                        blk[32*j + 8*i +: 8] = WrData[8*i +: 8];
                    end
                end
                Mem[ExpKey[idx]] = blk;
            end
        end
        RdValid <= OutEn[idx];
        RdData  <= OutData[idx];
        ExpEn[idx] = 1'b0;
        OutEn[idx] = 1'b0;
    endtask:data_clock

    // Runs the device once per rising edge of CK.
    always @(posedge Ck)
    begin
        Now++;
        if (($realtime - LastEdge) > 1.0)
        begin
            CkStable = 0;
        end
        else
        begin
            CkStable++;
        end
        LastEdge = $realtime;
        if (ResetN === 1'b0)
        begin
            if (St != StReset)
            begin
                clear_state();
                St       = StReset;
                LowStart = Now;
            end
        end
        else if (ResetN === 1'b1)
        begin
            running_clock();
        end
        data_clock();
        if (RefSeen && (Now >= NextDue))
        begin
            NextDue += N_REFI;
            Owed++;
            if (Owed > 4)
            begin
                fail("TREF_POSTPONED");
            end
        end
        if (CsN === 1'b0)
        begin
            CsLowRun++;
            CaRun = 0;
        end
        else
        begin
            CsLowRun = 0;
            if (Ca === PrevCa)
            begin
                CaRun++;
            end
            else
            begin
                CaRun = 1;
            end
        end
        PrevCa = Ca;
    end

endmodule

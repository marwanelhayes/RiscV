import uvm_pkg::*;
import ddr5_tb_pkg::*;

// Used by the checker trace runs as a simulation top.
module ddr5_trace_top;

    timeunit 1ns;
    timeprecision 1ps;

    localparam logic [13:0] IDLE_CA = 14'h3FFF;
    localparam logic [13:0] REF_CA  = 14'h0013;
    localparam logic [13:0] PRE_CA  = 14'h000B;
    localparam logic [13:0] SREF_CA = 14'h0017;

    string            Tr;
    string            Kind;
    bit               Bad;

    logic             Ck = 1'b0;
    logic             DfiClk = 1'b0;
    logic             Aclk = 1'b0;
    logic             Rst = 1'b1;
    bit               ClkOn = 1'b1;

    longint           Clock;
    int               Pos;
    logic [3:0]       AccCs;
    logic [3:0][13:0] AccCa;
    bit               RstN;
    bit               Req;
    bit               Stage;
    bit               DrainCs = 1'b1;
    logic [143:0]     DataAt [longint];
    ddr5_mark_t       RefM;

    logic             AxiRst = 1'b1;
    logic [3:0]       AWId = '0;
    logic [31:0]      AWAddr = '0;
    logic [7:0]       AWLen = '0;
    logic [2:0]       AWSize = '0;
    logic [1:0]       AWBurst = 2'b01;
    logic             AWValid = 1'b0;
    logic             AWReady = 1'b0;
    logic [31:0]      WData = '0;
    logic [3:0]       WStrb = '1;
    logic             WLast = 1'b0;
    logic             WValid = 1'b0;
    logic             WReady = 1'b0;
    logic [3:0]       BId = '0;
    logic [1:0]       BResp = '0;
    logic             BValid = 1'b0;
    logic             BReady = 1'b0;
    logic [3:0]       ARId = '0;
    logic [31:0]      ARAddr = '0;
    logic [7:0]       ARLen = '0;
    logic [2:0]       ARSize = '0;
    logic [1:0]       ARBurst = 2'b01;
    logic             ARValid = 1'b0;
    logic             ARReady = 1'b0;
    logic [3:0]       RId = '0;
    logic [31:0]      RData = '0;
    logic [1:0]       RResp = '0;
    logic             RLast = 1'b0;
    logic             RValid = 1'b0;
    logic             RReady = 1'b0;

    logic             PSel = 1'b0;
    logic             PEnable = 1'b0;
    logic             PWrite = 1'b0;
    logic [11:0]      PAddr = '0;
    logic [31:0]      PWData = '0;
    logic [3:0]       PStrb = '0;
    logic             PReady = 1'b1;
    logic             PSlvErr = 1'b0;

    logic             WrEn = 1'b0;
    logic             Full = 1'b0;
    logic             RdEn = 1'b0;
    logic             Empty = 1'b0;
    logic [7:0]       FifoData = '0;

    logic             ReqRdEn = 1'b0;
    logic             ReqEmpty = 1'b1;
    logic             ReqWrite = 1'b0;
    logic             RspRdEn = 1'b0;
    logic             RspEmpty = 1'b1;

    ddr5_phy_interface phy_intf (.DfiClk(DfiClk), .rst(Rst));

    ddr5_phy Phy (.intf(phy_intf), .Ck(Ck));

    ddr5_dfi_sva DfiSva (.intf(phy_intf));

    ddr5_axi_sva #(.DATA_WIDTH(32), .ID_WIDTH(4)) AxiSva (.clk(Aclk), .rst(AxiRst), .*);

    APB_Assertions #(.OFF_W(12)) ApbSva
    (
        .clk    (Aclk),
        .rst    (Rst),
        .PSel   (PSel),
        .PSelAny(PSel),
        .PEnable(PEnable),
        .PWrite (PWrite),
        .PAddr  (PAddr),
        .PWData (PWData),
        .PStrb  (PStrb),
        .PReady (PReady),
        .PSlvErr(PSlvErr)
    );

    ddr5_fifo_sva #(.WIDTH(8)) FifoSva
    (
        .WrClk (Aclk),
        .WrRst (Rst),
        .WrEn  (WrEn),
        .WrData(FifoData),
        .Full  (Full),
        .RdClk (Aclk),
        .RdRst (Rst),
        .RdEn  (RdEn),
        .RdData(FifoData),
        .Empty (Empty)
    );

    ddr5_credit_sva CreditSva
    (
        .DfiClk  (DfiClk),
        .rst     (Rst),
        .ReqRdEn (ReqRdEn),
        .ReqEmpty(ReqEmpty),
        .ReqWrite(ReqWrite),
        .clk     (Aclk),
        .RspRdEn (RspRdEn),
        .RspEmpty(RspEmpty)
    );

    // Makes CK and DfiClk, with every fourth CK edge on a DfiClk edge.
    initial
    begin
        #1;
        forever
        begin
            if (ClkOn)
            begin
                for (int p = 0; p < 4; p++)
                begin
                    Ck     = 1'b1;
                    DfiClk = (p < 2);
                    #0.312;
                    Ck = 1'b0;
                    #0.313;
                end
            end
            else
            begin
                #2.5;
            end
        end
    end

    // Makes the clock of the AXI, APB and queue traces.
    always #5 Aclk = !Aclk;

    // Appends one device clock and drives the port when a controller clock is full.
    task automatic tick(logic cs, logic [13:0] ca);
        longint c;
        AccCs[Pos] = cs;
        AccCa[Pos] = ca;
        Pos++;
        Clock++;
        if (Pos == 4)
        begin
            Pos = 0;
            c   = Clock / 4 - 1;
            phy_intf.DfiCsN     <= AccCs;
            phy_intf.DfiCa      <= AccCa;
            phy_intf.DfiResetN  <= RstN;
            phy_intf.TrainReq   <= Req;
            phy_intf.TrainStage <= Stage;
            phy_intf.DfiWrEn    <= 1'b0;
            if (DataAt.exists(c))
            begin
                phy_intf.DfiWrEn                             <= 1'b1;
                {phy_intf.DfiWrMask, phy_intf.DfiWrData} <= DataAt[c];
                DataAt.delete(c);
            end
            @(posedge DfiClk);
        end
    endtask:tick

    // Sends n device clocks with one CS level and CA high.
    task automatic hold(logic cs, longint n);
        for (longint i = 0; i < n; i++)
        begin
            tick(cs, IDLE_CA);
        end
    endtask:hold

    // Deselects up to the given device clock.
    task automatic go(longint t);
        if (t < Clock)
        begin
            uvm_report_fatal("DDR5_TRACE", $sformatf("clock %0d is already past", t));
        end
        hold(1'b1, t - Clock);
    endtask:go

    // Returns the next phase 0 clock at or after t.
    function automatic longint align(longint t);
        return ((t + 3) / 4) * 4;
    endfunction:align

    // Returns the clock that lies n device clocks after an earlier command.
    function automatic longint later(ddr5_mark_t m, bit two, longint n);
        return n - ddr5_gap(m, 0, two);
    endfunction:later

    // Sends a two-cycle command that starts at clock t.
    task automatic two_cycle(logic [13:0] ca1, logic [13:0] ca2, longint t, output ddr5_mark_t m,
                             input logic cs2 = 1'b1, input logic [13:0] flip = 14'h0000);
        go(t);
        m.R2 = t;
        m.R1 = t + 2;
        tick(1'b0, ca1);
        tick(1'b1, ca1 ^ flip);
        tick(cs2, ca2);
        tick(1'b1, ca2);
    endtask:two_cycle

    // Sends ACTIVATE to bank b.
    task automatic act(logic [3:0] b, longint t, output ddr5_mark_t m);
        two_cycle({4'b0000, b, 4'h1, 2'b00}, 14'h0000, t, m);
    endtask:act

    // Sends READ to bank b, with auto-precharge unless ap is 0.
    task automatic rd(logic [3:0] b, longint t, output ddr5_mark_t m, input bit ap = 1'b1);
        two_cycle({4'b0000, b, 1'b1, 5'b11101}, {3'b000, !ap, 10'b00_0000_0000}, t, m);
    endtask:rd

    // Sends WRITE to bank b and places its two data words, late controller clocks after their position.
    task automatic wr(logic [3:0] b, longint t, output ddr5_mark_t m, input bit ap = 1'b1, input bit full = 1'b1,
                      input logic [15:0] mask = 16'hFFFF, input int late = 0);
        DataAt[t / 4 + 5 + late] = {mask, {4{32'h5A5A_0F0F}}};
        DataAt[t / 4 + 6 + late] = {mask, {4{32'hA5A5_F0F0}}};
        two_cycle({4'b0000, b, 1'b1, 5'b01101}, {2'b00, full, !ap, 10'b00_0000_0000}, t, m);
    endtask:wr

    // Sends a mode register write.
    task automatic mrw(logic [7:0] mr, logic [7:0] op, longint t, output ddr5_mark_t m);
        two_cycle({1'b0, mr, 5'b00101}, {6'b000000, op}, t, m);
    endtask:mrw

    // Sends REFRESH at clock t.
    task automatic refr(longint t, output ddr5_mark_t m);
        go(t);
        m.R2 = t;
        m.R1 = t;
        tick(1'b0, REF_CA);
        tick(1'b1, REF_CA);
    endtask:refr

    // Sends a multicycle MPC whose last selected clock is t.
    task automatic mpc(logic [7:0] op, longint t, output ddr5_mark_t m,
                       input int len = 4, input int setup = 4, input int hold_n = 4);
        logic [13:0] ca;
        ca   = {1'b0, op, 5'b01111};
        m.R2 = t;
        m.R1 = t;
        go(t - len + 1 - setup);
        repeat (setup)
        begin
            tick(1'b1, ca);
        end
        repeat (len)
        begin
            tick(1'b0, ca);
        end
        repeat (hold_n)
        begin
            tick(1'b1, ca);
        end
    endtask:mpc

    // Runs one training handshake, with a REFRESH inside it on request.
    task automatic train(bit s, input bit send_ref = 1'b0);
        ddr5_mark_t m;
        Stage = s;
        Req   = 1'b1;
        if (send_ref)
        begin
            refr(align(Clock + 16), m);
        end
        while (phy_intf.TrainDone !== 1'b1)
        begin
            hold(1'b1, 4);
        end
        Req = 1'b0;
        while (phy_intf.TrainDone !== 1'b0)
        begin
            hold(1'b1, 4);
        end
    endtask:train

    // Holds RESET_n low for len clocks from a phase 0 clock, with CS low in the last tail clocks.
    task automatic reset_pulse(longint len, longint tail);
        Phy.RiseDelay = int'(len % 4);
        RstN          = 1'b0;
        for (longint i = 0; i < len; i++)
        begin
            if (i == (len - (len % 4)))
            begin
                RstN = 1'b1;
            end
            tick(i < (len - tail), IDLE_CA);
        end
        RstN = 1'b1;
    endtask:reset_pulse

    // Initializes the device and moves the one time or order under test to its limit.
    task automatic bring_up(output bit done);
        ddr5_mark_t m;
        ddr5_mark_t latch;
        longint     len;
        longint     tail;
        longint     tf;
        done = 1'b0;
        phy_intf.ShortInit = !((Tr == "tinit1") || (Tr == "tinit3"));
        len = 64;
        if (Tr == "tinit1")
        begin
            len = ddr5_nck(64'd200_000_000) - Bad;
        end
        else if (Tr == "tinit3")
        begin
            len = ddr5_nck(64'd200_000_000) + 3;
        end
        tail = len;
        if (Tr == "tinit2")
        begin
            tail = ddr5_nck(64'd10_000) - Bad;
        end
        reset_pulse(len, tail);
        if (Tr == "tinit1")
        begin
            DrainCs = 1'b0;
            return;
        end
        if (Tr == "tinit3")
        begin
            hold(1'b0, ddr5_nck(64'd4_000_000_000) - Bad);
        end
        else
        begin
            hold(1'b0, 64);
        end
        if (Tr == "tinit4")
        begin
            hold(1'b1, ddr5_nck(64'd2_000_000) - Bad);
        end
        else
        begin
            go(align(Clock + ddr5_nck(64'd2_000_000)));
        end
        if (Tr == "tcksrx")
        begin
            ClkOn = 1'b0;
            #20;
            ClkOn = 1'b1;
            hold(1'b1, ddr5_nck(64'd3_500, 8) - 1 - Bad);
        end
        if (Tr == "tinit5")
        begin
            hold(1'b0, ddr5_nck(64'd0, 3) - Bad);
        end
        else
        begin
            hold(1'b0, 8);
        end
        tf = Clock;
        if ((Tr == "access_before_ready") && Bad)
        begin
            act(4'd0, align(tf + 480), m);
            return;
        end
        if (Tr == "txpr")
        begin
            mpc(8'h80, tf + ddr5_nck(64'd295_000) - Bad, m);
        end
        else if (!((Tr == "mpc_order") && Bad))
        begin
            mpc(8'h80, align(tf + 480) + 3, m);
        end
        mpc(8'h02, align(tf + 560) + 3, m);
        mpc(8'h05, align(Clock + 32) + 3, m);
        mpc(8'h04, align(later(m, 1'b0, 1600)) + 3, latch);
        go(align(later(latch, 1'b1, 64)));
        if ((Tr == "mrw_before_training") && Bad)
        begin
            mrw(8'd0, 8'h08, Clock, m);
        end
        train(1'b0);
        mrw(8'd0, 8'h08, align(Clock + 32), m);
        mrw(8'd4, 8'h00, align(Clock + 32), m);
        mrw(8'd5, 8'h20, align(Clock + 32), m);
        mrw(8'd6, 8'h00, align(Clock + 32), m);
        mrw(8'd8, 8'h08, align(Clock + 32), m);
        train(1'b1);
        refr(align(Clock + 64), RefM);
        go(align(RefM.R1 + 512));
        done = 1'b1;
    endtask:bring_up

    // Brings the device up and plays the commands of one command port trace.
    task automatic device_trace();
        ddr5_mark_t a;
        ddr5_mark_t b;
        ddr5_mark_t c;
        longint     t0;
        logic [3:0] other;
        bit         ready;
        DfiSva.PhaseCheck = (Tr == "phase_not_zero");
        bring_up(ready);
        t0    = Clock;
        other = 4'd1;
        if ((Tr == "tccd_ww_other") || (Tr == "twtr_s") || (Tr == "trrd_s"))
        begin
            other = 4'd4;
        end
        // Plays the commands of the named trace after the initialization.
        case (Tr)
            "tinit1", "tinit2", "tinit3", "tinit4", "tinit5", "txpr", "tcksrx", "mpc_order", "mrw_before_training": ;
            "access_before_ready":
            begin
                if (ready)
                begin
                    act(4'd0, t0, a);
                end
            end
            "trcd":
            begin
                act(4'd0, t0, a);
                rd(4'd0, later(a, 1'b1, ddr5_nck(64'd16_250) - Bad), b);
            end
            "trp":
            begin
                act(4'd0, t0, a);
                rd(4'd0, later(a, 1'b1, 26), b);
                refr(later(a, 1'b0, ddr5_nck(64'd32_000) + ddr5_nck(64'd16_250) - Bad), c);
            end
            "trc":
            begin
                act(4'd0, t0, a);
                rd(4'd0, later(a, 1'b1, 26), b);
                act(4'd0, later(a, 1'b1, ddr5_nck(64'd32_000) + ddr5_nck(64'd16_250) - Bad), c);
            end
            "trtp_act":
            begin
                act(4'd0, t0, a);
                rd(4'd0, later(a, 1'b1, 64), b);
                act(4'd0, later(b, 1'b1, ddr5_nck(64'd7_500, 12) + ddr5_nck(64'd16_250) - Bad), c);
            end
            "twr_act":
            begin
                act(4'd0, t0, a);
                wr(4'd0, later(a, 1'b1, 32), b);
                act(4'd0, later(b, 1'b1, 24 + 8 + ddr5_nck(64'd30_000) + ddr5_nck(64'd16_250) - Bad), c);
            end
            "tccd_rr", "tccd_ww_full", "tccd_ww_partial", "tccd_ww_other", "trtw", "twtr_l", "twtr_s":
            begin
                act(4'd0, t0, a);
                act(other, later(a, 1'b1, 32), b);
                // Sends the first and the second access of the pair.
                case (Tr)
                    "tccd_rr":
                    begin
                        rd(4'd0, later(b, 1'b1, 32), c);
                        rd(other, later(c, 1'b1, ddr5_nck(64'd5_000, 8) - Bad), a);
                    end
                    "tccd_ww_full":
                    begin
                        wr(4'd0, later(b, 1'b1, 32), c);
                        wr(other, later(c, 1'b1, ddr5_nck(64'd10_000, 16) - Bad), a);
                    end
                    "tccd_ww_partial":
                    begin
                        wr(4'd0, later(b, 1'b1, 32), c);
                        wr(other, later(c, 1'b1, ddr5_nck(64'd20_000, 32) - Bad), a, 1'b1, 1'b0, 16'hFFFE);
                    end
                    "tccd_ww_other":
                    begin
                        wr(4'd0, later(b, 1'b1, 32), c);
                        wr(other, later(c, 1'b1, ddr5_nck(64'd0, 8) - Bad), a);
                    end
                    "trtw":
                    begin
                        rd(4'd0, later(b, 1'b1, 32), c);
                        wr(other, later(c, 1'b1, 16 - Bad), a);
                    end
                    "twtr_l":
                    begin
                        wr(4'd0, later(b, 1'b1, 32), c);
                        rd(other, later(c, 1'b1, 24 + 8 + ddr5_nck(64'd10_000, 16) - Bad), a);
                    end
                    default:
                    begin
                        wr(4'd0, later(b, 1'b1, 32), c);
                        rd(other, later(c, 1'b1, 24 + 8 + ddr5_nck(64'd2_500, 4) - Bad), a);
                    end
                endcase
            end
            "tccd_wtra":
            begin
                act(4'd0, t0, a);
                wr(4'd0, later(a, 1'b1, 32), b, 1'b0);
                rd(4'd0, later(b, 1'b1, 24 + 8 + ddr5_nck(64'd30_000) - ddr5_nck(64'd7_500, 12) - Bad), c);
            end
            "trrd_l", "trrd_s":
            begin
                act(4'd0, t0, a);
                act(other, later(a, 1'b1, ddr5_nck(64'd5_000, 8) - Bad), b);
            end
            "tfaw":
            begin
                act(4'd0, t0, a);
                act(4'd4, t0 + 8, b);
                act(4'd8, t0 + 16, b);
                act(4'd12, t0 + 24, b);
                act(4'd1, later(a, 1'b1, ddr5_nck(64'd25_000, 40) - Bad), b);
            end
            "trfc1":
            begin
                refr(t0, a);
                act(4'd0, later(a, 1'b1, ddr5_nck(64'd295_000) - Bad), b);
            end
            "tref_postponed":
            begin
                refr(later(RefM, 1'b0, ddr5_nck_max(64'd19_500_000) + Bad), a);
            end
            "tref_window":
            begin
                a = RefM;
                repeat (4)
                begin
                    refr(later(a, 1'b0, 600), a);
                end
                refr(later(RefM, 1'b0, ddr5_nck_max(64'd3_900_000) - Bad), a);
            end
            "tmrw":
            begin
                mrw(8'd4, 8'h00, t0, a);
                mrw(8'd8, 8'h08, later(a, 1'b1, ddr5_nck(64'd5_000, 8) - Bad), b);
            end
            "tmrd":
            begin
                mrw(8'd4, 8'h00, t0, a);
                act(4'd0, later(a, 1'b1, ddr5_nck(64'd14_000, 16) - Bad), b);
            end
            "tmpc_delay":
            begin
                mpc(8'h80, t0 + 15, a);
                act(4'd0, later(a, 1'b1, ddr5_nck(64'd14_000, 16) - Bad), b);
            end
            "tmpc_cs_short":
            begin
                mpc(8'h80, t0 + 15, a, ddr5_nck(64'd0, 4) - Bad);
            end
            "tmpc_cs_long":
            begin
                mpc(8'h80, t0 + 15, a, 8 + Bad);
            end
            "tmpc_setup":
            begin
                mpc(8'h80, t0 + 15, a, 4, ddr5_nck(64'd0, 3) - Bad);
            end
            "tmpc_hold":
            begin
                mpc(8'h80, t0 + 15, a, 4, 4, ddr5_nck(64'd0, 3) - Bad);
            end
            "tzqcal":
            begin
                mpc(8'h05, t0 + 15, a);
                mpc(8'h04, later(a, 1'b0, ddr5_nck(64'd1_000_000) - Bad), b);
            end
            "tzqlat":
            begin
                mpc(8'h05, t0 + 15, a);
                mpc(8'h04, later(a, 1'b0, 1600), b);
                refr(later(b, 1'b0, ddr5_nck(64'd30_000, 8) - Bad), c);
            end
            "tdllk":
            begin
                mpc(8'h02, t0 + 15, a);
                act(4'd0, later(a, 1'b1, 900), b);
                rd(4'd0, later(a, 1'b1, ddr5_nck(64'd0, 1024) - Bad), c);
            end
            "trfc_after_dll":
            begin
                mpc(8'h02, t0 + 15, a);
                refr(later(a, 1'b0, ddr5_nck(64'd295_000) - Bad), b);
            end
            "tpw_reset":
            begin
                reset_pulse(ddr5_nck(64'd1_000_000) - Bad, ddr5_nck(64'd1_000_000) - Bad);
                hold(1'b0, 64);
            end
            "act_open_bank":
            begin
                act(4'd0, t0, a);
                act({3'b000, !Bad}, later(a, 1'b1, 100), b);
            end
            "rd_closed_bank":
            begin
                act(4'd0, t0, a);
                rd({2'b00, Bad, 1'b0}, later(a, 1'b1, 32), b);
            end
            "wr_wrong_row":
            begin
                act(4'd0, t0, a);
                wr({3'b000, Bad}, later(a, 1'b1, 32), b);
            end
            "ref_open_bank", "mrw_open_bank", "mpc_open_bank":
            begin
                act(4'd0, t0, a);
                if (!Bad)
                begin
                    rd(4'd0, later(a, 1'b1, 32), b);
                end
                if (Tr == "ref_open_bank")
                begin
                    refr(later(a, 1'b0, 200), c);
                end
                else if (Tr == "mrw_open_bank")
                begin
                    mrw(8'd4, 8'h00, later(a, 1'b1, 200), c);
                end
                else
                begin
                    mpc(8'h05, later(a, 1'b0, 200), c);
                end
            end
            "mpc_reserved":
            begin
                if (Bad)
                begin
                    mpc(8'h03, t0 + 15, a);
                end
                else
                begin
                    mpc(8'h80, t0 + 15, a);
                end
            end
            "cs_second_half":
            begin
                two_cycle(14'h0010, 14'h0000, t0, a, !Bad);
            end
            "cs_consecutive":
            begin
                tick(1'b0, REF_CA);
                tick(!Bad, REF_CA);
            end
            "illegal_command":
            begin
                if (Bad)
                begin
                    tick(1'b0, SREF_CA);
                end
                else
                begin
                    refr(t0, a);
                end
            end
            "pre_sent":
            begin
                act(4'd0, t0, a);
                go(later(a, 1'b0, 100));
                if (Bad)
                begin
                    tick(1'b0, PRE_CA);
                end
                else
                begin
                    rd(4'd0, Clock, b);
                end
            end
            "unused_bit_high":
            begin
                tick(1'b0, REF_CA | {Bad, 13'd0});
                tick(1'b1, REF_CA | {Bad, 13'd0});
            end
            "ca_half_not_held":
            begin
                two_cycle(14'h0010, 14'h0000, t0, a, 1'b1, {11'd0, Bad, 2'b00});
            end
            "des_ca_low":
            begin
                if (Bad)
                begin
                    tick(1'b1, 14'h0000);
                end
                else
                begin
                    tick(1'b1, IDLE_CA);
                end
            end
            "phase_not_zero":
            begin
                refr(t0 + 2 * Bad, a);
            end
            "wrp_with_mask":
            begin
                act(4'd0, t0, a);
                wr(4'd0, later(a, 1'b1, 32), b, 1'b1, Bad, 16'hFFFE);
            end
            "wr_data_position":
            begin
                act(4'd0, t0, a);
                wr(4'd0, later(a, 1'b1, 32), b, 1'b1, 1'b1, 16'hFFFF, int'(Bad));
            end
            "train_not_des":
            begin
                train(1'b1, Bad);
                refr(align(Clock + 512), a);
            end
            "train_req_drop":
            begin
                Stage = 1'b0;
                Req   = 1'b1;
                hold(1'b1, 16);
                if (Bad)
                begin
                    Req = 1'b0;
                end
                else
                begin
                    train(1'b0);
                end
            end
            default: uvm_report_fatal("DDR5_TRACE", {"unknown trace ", Tr});
        endcase
        hold(DrainCs, 96);
        repeat (4)
        begin
            @(posedge DfiClk);
        end
    endtask:device_trace

    // Compares the rounding function with worked values; the bad kind expects one wrong value.
    task automatic rounding_trace();
        longint unsigned ps [5];
        int unsigned     nck [5];
        ps  = '{64'd16_250, 64'd30_000, 64'd7_500, 64'd32_000, 64'd295_000};
        nck = '{26, 48, 12, 52, 471};
        nck[0] += Bad;
        for (int i = 0; i < 5; i++)
        begin
            // Checks one minimum time against its clock count.
            a_rounding_vectors: assert (ddr5_nck(ps[i]) == nck[i])
                else uvm_report_error("DDR5_ROUNDING_VECTORS", $sformatf("%0d ps gives %0d clocks", ps[i], ddr5_nck(ps[i])));
            // Covers a matching minimum time.
            a_rounding_vectors_cover: cover (ddr5_nck(ps[i]) == nck[i]);
        end
        // Checks one maximum time against its clock count.
        a_rounding_max: assert (ddr5_nck_max(64'd19_500_000) == 31200)
            else uvm_report_error("DDR5_ROUNDING_VECTORS", "maximum time is not rounded down");
        // Covers a matching maximum time.
        a_rounding_max_cover: cover (ddr5_nck_max(64'd19_500_000) == 31200);
    endtask:rounding_trace

    // Waits n falling edges of the slow clock.
    task automatic cyc(int n = 1);
        repeat (n)
        begin
            @(negedge Aclk);
        end
    endtask:cyc

    // Sends one accepted write address.
    task automatic aw(logic [31:0] addr, logic [7:0] len, logic [1:0] burst);
        AWAddr  = addr;
        AWLen   = len;
        AWSize  = 3'd2;
        AWBurst = burst;
        AWValid = 1'b1;
        AWReady = 1'b1;
        cyc();
        AWValid = 1'b0;
    endtask:aw

    // Sends one accepted write transfer.
    task automatic w(logic last);
        WLast  = last;
        WValid = 1'b1;
        WReady = 1'b1;
        cyc();
        WValid = 1'b0;
    endtask:w

    // Sends one accepted read address.
    task automatic ar(logic [7:0] len);
        ARLen   = len;
        ARSize  = 3'd2;
        ARValid = 1'b1;
        ARReady = 1'b1;
        cyc();
        ARValid = 1'b0;
    endtask:ar

    // Plays one AXI trace.
    task automatic axi_trace();
        AxiRst = 1'b0;
        cyc(2);
        AxiRst = 1'b1;
        cyc(2);
        // Drives the channel signals of the named AXI rule.
        case (Tr)
            "axi_bvalid_drop", "axi_b_payload_change":
            begin
                aw(32'h0, 8'd0, 2'b01);
                w(1'b1);
                BValid = 1'b1;
                cyc(2);
                if (Bad && (Tr == "axi_bvalid_drop"))
                begin
                    BValid = 1'b0;
                end
                else if (Bad)
                begin
                    BResp = 2'b10;
                end
                cyc(2);
                BReady = 1'b1;
                cyc();
                BValid = 1'b0;
            end
            "axi_rvalid_drop", "axi_r_payload_change":
            begin
                ar(8'd0);
                RLast  = 1'b1;
                RValid = 1'b1;
                cyc(2);
                if (Bad && (Tr == "axi_rvalid_drop"))
                begin
                    RValid = 1'b0;
                end
                else if (Bad)
                begin
                    RData = 32'h1;
                end
                cyc(2);
                RReady = 1'b1;
                cyc();
                RValid = 1'b0;
            end
            "axi_rlast_position":
            begin
                ar(8'd1);
                RValid = 1'b1;
                RReady = 1'b1;
                RLast  = Bad;
                cyc();
                RLast = 1'b1;
                if (!Bad)
                begin
                    cyc();
                end
                RValid = 1'b0;
            end
            "axi_bvalid_before_wlast":
            begin
                aw(32'h0, 8'd1, 2'b01);
                w(1'b0);
                if (!Bad)
                begin
                    w(1'b1);
                end
                BValid = 1'b1;
                BReady = 1'b1;
                cyc();
                BValid = 1'b0;
            end
            "axi_rvalid_no_request":
            begin
                if (!Bad)
                begin
                    ar(8'd0);
                end
                RValid = 1'b1;
                RReady = 1'b1;
                RLast  = 1'b1;
                cyc();
                RValid = 1'b0;
            end
            "axi_valid_in_reset":
            begin
                AxiRst = 1'b0;
                BValid = Bad;
                cyc(2);
                BValid = 1'b0;
                AxiRst = 1'b1;
            end
            "axi_m_awvalid_drop":
            begin
                AWValid = 1'b1;
                cyc(2);
                AWValid = !Bad;
                AWReady = !Bad;
                cyc();
                AWValid = 1'b0;
            end
            "axi_m_arvalid_drop":
            begin
                ARValid = 1'b1;
                cyc(2);
                ARValid = !Bad;
                ARReady = !Bad;
                cyc();
                ARValid = 1'b0;
            end
            "axi_m_wvalid_drop":
            begin
                WLast  = 1'b1;
                WValid = 1'b1;
                cyc(2);
                WValid = !Bad;
                WReady = !Bad;
                cyc();
                WValid = 1'b0;
            end
            "axi_m_wlast_position":
            begin
                aw(32'h0, 8'd1, 2'b01);
                w(Bad);
                if (!Bad)
                begin
                    w(1'b1);
                end
            end
            "axi_m_cross_4k":
            begin
                aw(32'h0FF8 + {29'd0, Bad, 2'b00}, 8'd1, 2'b01);
            end
            "axi_m_wrap_length":
            begin
                aw(32'h0, 8'd3 - 8'(Bad), 2'b10);
            end
            "axi_m_wrap_align":
            begin
                aw(32'h4 - {30'd0, Bad, 1'b0}, 8'd1, 2'b10);
            end
            "axi_m_fixed_length":
            begin
                aw(32'h0, 8'd15 + 8'(Bad), 2'b00);
            end
            default: uvm_report_fatal("DDR5_TRACE", {"unknown trace ", Tr});
        endcase
        cyc(3);
    endtask:axi_trace

    // Plays one APB trace: one transfer with the named defect in the bad kind.
    task automatic apb_trace();
        cyc(2);
        PSel   = 1'b1;
        PWrite = (Tr != "apb_strobe_on_read");
        PAddr  = 12'h010;
        PStrb  = 4'h0;
        if (PWrite || Bad)
        begin
            PStrb = 4'hF;
        end
        if (!((Tr == "apb_no_setup") && Bad))
        begin
            cyc();
        end
        if ((Tr == "apb_setup_two_cycles") && Bad)
        begin
            cyc();
        end
        PEnable = 1'b1;
        if ((Tr == "apb_payload_change") && Bad)
        begin
            PAddr = 12'h014;
        end
        if (Tr == "apb_change_in_wait")
        begin
            PReady = 1'b0;
            cyc(2);
            if (Bad)
            begin
                PWData = 32'h1;
            end
            cyc();
            PReady = 1'b1;
        end
        cyc();
        PSel    = 1'b0;
        PEnable = 1'b0;
        cyc(3);
    endtask:apb_trace

    // Plays one queue trace.
    task automatic fifo_trace();
        cyc(2);
        if (Tr == "fifo_push_full")
        begin
            WrEn = 1'b1;
            cyc();
            Full = 1'b1;
            WrEn = Bad;
        end
        else
        begin
            RdEn = 1'b1;
            cyc();
            Empty = 1'b1;
            RdEn  = Bad;
        end
        cyc();
        WrEn = 1'b0;
        RdEn = 1'b0;
        cyc(3);
    endtask:fifo_trace

    // Takes five read requests, with one response taken before the fifth in the clean kind.
    task automatic credit_trace();
        cyc(2);
        @(negedge DfiClk);
        ReqEmpty = 1'b0;
        ReqRdEn  = 1'b1;
        repeat (4)
        begin
            @(negedge DfiClk);
        end
        ReqRdEn = 1'b0;
        if (!Bad)
        begin
            cyc();
            RspEmpty = 1'b0;
            RspRdEn  = 1'b1;
            cyc();
            RspRdEn = 1'b0;
        end
        @(negedge DfiClk);
        ReqRdEn = 1'b1;
        @(negedge DfiClk);
        ReqRdEn = 1'b0;
        cyc(3);
    endtask:credit_trace

    // Reads the plusargs, plays the named trace and ends the run with the report summary.
    initial
    begin
        uvm_report_server server;
        if (!$value$plusargs("TRACE=%s", Tr))
        begin
            uvm_report_fatal("DDR5_TRACE", "no +TRACE plusarg");
        end
        if (!$value$plusargs("KIND=%s", Kind) || !((Kind == "clean") || (Kind == "bad")))
        begin
            uvm_report_fatal("DDR5_TRACE", "+KIND must be clean or bad");
        end
        Bad = (Kind == "bad");
        phy_intf.TrainReq = 1'b0;
        #0.1;
        Rst = 1'b0;
        #0.1;
        Rst = 1'b1;
        // Selects the player of the trace.
        case (Tr)
            "rounding_vectors": rounding_trace();
            "fifo_push_full", "fifo_pop_empty": fifo_trace();
            "credit_five": credit_trace();
            "apb_no_setup", "apb_setup_two_cycles", "apb_payload_change", "apb_change_in_wait", "apb_strobe_on_read": apb_trace();
            "axi_bvalid_drop", "axi_rvalid_drop", "axi_b_payload_change", "axi_r_payload_change", "axi_rlast_position",
            "axi_bvalid_before_wlast", "axi_rvalid_no_request", "axi_valid_in_reset", "axi_m_awvalid_drop", "axi_m_arvalid_drop",
            "axi_m_wvalid_drop", "axi_m_wlast_position", "axi_m_cross_4k", "axi_m_wrap_length", "axi_m_wrap_align",
            "axi_m_fixed_length": axi_trace();
            default: device_trace();
        endcase
        $display("TRACE %s %s DONE", Tr, Kind);
        server = uvm_report_server::get_server();
        server.report_summarize();
        $finish;
    end

endmodule

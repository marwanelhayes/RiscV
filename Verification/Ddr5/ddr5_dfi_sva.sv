import uvm_pkg::*;
import ddr5_tb_pkg::*;

// Instantiated in ddr5_top and ddr5_trace_top on the PHY port.
module ddr5_dfi_sva (ddr5_phy_interface intf);

    bit          PhaseCheck = 1'b1;
    logic        PrevCsN = 1'b1;
    int          Left;
    int          Pos;
    ddr5_cmd_t   Cmd;
    logic [13:0] HeldCa;
    bit          Trained;
    bit          MpcHold;
    logic [13:0] MpcCa;
    int          SetupRun;
    logic [13:0] SetupCa;

    // Returns the CA bits that the device does not use in one half of a command.
    function automatic logic [13:0] unused_mask(ddr5_cmd_t cmd, bit second);
        logic [13:0] mask;
        mask = 14'h0000;
        // Selects the unused bits of each command.
        case (cmd)
            DDR5_ACT:
            begin
                mask = 14'h3C00;
                if (second)
                begin
                    mask = 14'h3000;
                end
            end
            DDR5_RD:
            begin
                mask = 14'h3C00;
                if (second)
                begin
                    mask = 14'h3B00;
                end
            end
            DDR5_WR:
            begin
                mask = 14'h3C00;
                if (second)
                begin
                    mask = 14'h3301;
                end
            end
            DDR5_MRW:
            begin
                mask = 14'h2000;
                if (second)
                begin
                    mask = 14'h3B00;
                end
            end
            DDR5_REF: mask = 14'h3BE0;
            DDR5_MPC: mask = 14'h2000;
            default:  mask = 14'h0000;
        endcase
        return mask;
    endfunction:unused_mask

    // Follows one device clock of the command port and checks the form of the commands.
    task automatic device_clock(int p, logic cs, logic [13:0] ca);
        bit half_bad;
        bit unused_bad;
        bit des_bad;
        bit phase_bad;
        bit pre_bad;
        bit mrw_bad;
        bit held;
        bit started;
        half_bad   = 1'b0;
        unused_bad = 1'b0;
        des_bad    = 1'b0;
        phase_bad  = 1'b0;
        pre_bad    = 1'b0;
        mrw_bad    = 1'b0;
        held       = 1'b0;
        started    = 1'b0;
        if (Left > 0)
        begin
            held = 1'b1;
            if (Pos == 2)
            begin
                HeldCa     = ca;
                unused_bad = (ca & unused_mask(Cmd, 1'b1)) !== 14'h0000;
            end
            else
            begin
                half_bad = ca !== HeldCa;
            end
            Pos++;
            Left--;
        end
        else if ((cs === 1'b0) && (PrevCsN === 1'b1))
        begin
            started = 1'b1;
            Cmd     = ddr5_decode(ca);
            if (SetupRun > 0)
            begin
                des_bad  = ca !== SetupCa;
                SetupRun = 0;
            end
            phase_bad = PhaseCheck && (p != 0);
            pre_bad   = ddr5_is_pre(ca);
            mrw_bad   = (Cmd == DDR5_MRW) && !Trained;
            if (Cmd == DDR5_MPC)
            begin
                MpcCa   = ca;
                MpcHold = 1'b1;
            end
            if (Cmd inside {DDR5_ACT, DDR5_RD, DDR5_WR, DDR5_MRW})
            begin
                Left = 3;
            end
            else if (Cmd == DDR5_REF)
            begin
                Left = 1;
            end
            Pos        = 1;
            HeldCa     = ca;
            unused_bad = (ca & unused_mask(Cmd, 1'b0)) !== 14'h0000;
        end
        else if (cs === 1'b1)
        begin
            if (!(MpcHold && (ca === MpcCa)))
            begin
                MpcHold = 1'b0;
                if ((SetupRun > 0) && (ca !== SetupCa))
                begin
                    des_bad  = 1'b1;
                    SetupRun = 0;
                end
                if (ca !== 14'h3FFF)
                begin
                    if ((ddr5_decode(ca) == DDR5_MPC) && (ca[13] === 1'b0) && (SetupRun < 32))
                    begin
                        SetupCa = ca;
                        SetupRun++;
                    end
                    else
                    begin
                        des_bad = 1'b1;
                    end
                end
            end
        end
        PrevCsN = cs;
        // Checks that CA holds each half of a two-cycle command and a REFRESH.
        a_ca_half_not_held: assert (!half_bad)
            else uvm_report_error("DDR5_CA_HALF_NOT_HELD", "CA changed while it must hold a command half");
        // Covers a held command half.
        a_ca_half_not_held_cover: cover (held && !half_bad);
        // Checks that every unused CA bit of a command is low.
        a_unused_bit_high: assert (!unused_bad)
            else uvm_report_error("DDR5_UNUSED_BIT_HIGH", "an unused CA bit is high in a command");
        // Covers a command with its unused bits low.
        a_unused_bit_high_cover: cover (started && !unused_bad);
        // Checks that CA is all high in a deselect clock outside the MPC setup and hold.
        a_des_ca_low: assert (!des_bad)
            else uvm_report_error("DDR5_DES_CA_LOW", "a CA bit is low in a deselect clock");
        // Covers a deselect clock with CA high.
        a_des_ca_low_cover: cover ((cs === 1'b1) && !held && (ca === 14'h3FFF));
        // Checks that a command starts at phase 0.
        a_phase_not_zero: assert (!phase_bad)
            else uvm_report_error("DDR5_PHASE_NOT_ZERO", "a command starts at a phase other than 0");
        // Covers a command that starts at phase 0.
        a_phase_not_zero_cover: cover (started && (p == 0));
        // Checks that no PRECHARGE command is sent.
        a_pre_sent: assert (!pre_bad)
            else uvm_report_error("DDR5_PRE_SENT", "a PRECHARGE command was sent");
        // Covers a command other than PRECHARGE.
        a_pre_sent_cover: cover (started && !pre_bad);
        // Checks that no mode register write precedes the first training.
        a_mrw_before_training: assert (!mrw_bad)
            else uvm_report_error("DDR5_MRW_BEFORE_TRAINING", "MRW before training stage 1 ended");
        // Covers a mode register write after training.
        a_mrw_before_training_cover: cover (started && (Cmd == DDR5_MRW) && Trained);
    endtask:device_clock

    // Checks the four device clocks of each controller clock.
    always @(posedge intf.DfiClk)
    begin
        if ((intf.rst !== 1'b1) || (intf.DfiResetN !== 1'b1))
        begin
            PrevCsN  = intf.DfiCsN[3];
            Left     = 0;
            MpcHold  = 1'b0;
            SetupRun = 0;
            Trained  = 1'b0;
        end
        else
        begin
            if (intf.TrainDone === 1'b1)
            begin
                Trained = 1'b1;
            end
            for (int p = 0; p < 4; p++)
            begin
                device_clock(p, intf.DfiCsN[p], intf.DfiCa[p]);
            end
            // Checks that only deselect is sent from the training request until done has fallen.
            a_train_not_des: assert (!(((intf.TrainReq === 1'b1) || (intf.TrainDone === 1'b1)) && (intf.DfiCsN !== 4'hF)))
                else uvm_report_error("DDR5_TRAIN_NOT_DES", "a command was sent during training");
            // Covers a deselected controller clock during training.
            a_train_not_des_cover: cover ((intf.TrainReq === 1'b1) && (intf.DfiCsN === 4'hF));
        end
    end

    // Checks that the training request and its stage hold until done rises.
    a_train_req_drop: assert property (@(posedge intf.DfiClk) disable iff ($sampled(intf.rst) !== 1'b1)
        intf.TrainReq && !intf.TrainDone |=> intf.TrainReq && $stable(intf.TrainStage))
        else uvm_report_error("DDR5_TRAIN_REQ_DROP", "the training request or stage changed before done");
    // Covers a request that waits for done.
    a_train_req_drop_cover: cover property (@(posedge intf.DfiClk) disable iff ($sampled(intf.rst) !== 1'b1)
        intf.TrainReq && !intf.TrainDone |=> intf.TrainReq && $stable(intf.TrainStage));

    // Checks that a new request rises only after done has fallen.
    a_train_req_early: assert property (@(posedge intf.DfiClk) disable iff ($sampled(intf.rst) !== 1'b1)
        $rose(intf.TrainReq) |-> !intf.TrainDone)
        else uvm_report_error("DDR5_TRAIN_REQ_DROP", "the training request rose while done was high");
    // Covers a request that rises with done low.
    a_train_req_early_cover: cover property (@(posedge intf.DfiClk) disable iff ($sampled(intf.rst) !== 1'b1)
        $rose(intf.TrainReq) |-> !intf.TrainDone);

endmodule

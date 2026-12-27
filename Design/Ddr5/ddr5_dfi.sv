import ddr5_pkg::*;

// Instantiated in ddr5_ctrl.
module ddr5_dfi
(
    input  logic             DfiClk,
    input  logic             DfiRst,

    input  cmd_t             InitCmd,
    input  cmd_t             SchedCmd,
    input  logic             DevResetN,
    input  logic             DevCsLow,
    input  logic [255:0]     SchedData,
    input  logic [31:0]      SchedStrb,

    output logic             DfiResetN,
    output logic [3:0]       DfiCsN,
    output logic [3:0][13:0] DfiCa,
    output logic             DfiWrEn,
    output logic [127:0]     DfiWrData,
    output logic [15:0]      DfiWrMask,
    input  logic             DfiRdValid,
    input  logic [127:0]     DfiRdData,

    output logic             RspWrEn,
    output logic [255:0]     RspData
);

    cmd_t             Cmd;
    logic [3:0]       CsN;
    logic [13:0]      CaHead;
    logic [13:0]      CaTail;
    logic [3:0][13:0] Ca;
    logic             IsMpc;

    logic             ResetNStage;
    logic [3:0]       CsNStage;
    logic [3:0][13:0] CaStage;
    logic             MpcStage;
    logic             MpcLow;

    logic [6:0]       WrShift;
    logic [255:0]     BlockData;
    logic [31:0]      BlockStrb;
    logic             RdHalf;

    // Selects the one active command of the two sources.
    always_comb
    begin
        Cmd = SchedCmd;
        if (InitCmd.Cmd != CMD_DES)
        begin
            Cmd = InitCmd;
        end
    end

    // Encodes CS_n and CA of the four device clocks, phase 0 in bit and element 0.
    always_comb
    begin
        CsN    = 4'b1111;
        CaHead = '1;
        CaTail = '1;
        IsMpc  = 1'b0;
        // Selects the command words of the command.
        case (Cmd.Cmd)
            CMD_ACT:
            begin
                CsN    = 4'b1110;
                CaHead = {4'b0, Cmd.BankGroup, Cmd.Bank, Cmd.Row[3:0], 2'b00};
                CaTail = {2'b0, Cmd.Row[15:4]};
            end
            CMD_RD:
            begin
                CsN    = 4'b1110;
                CaHead = {4'b0, Cmd.BankGroup, Cmd.Bank, 1'b1, 5'b11101};
                CaTail = {6'b0, Cmd.Column, 2'b00};
            end
            CMD_WR:
            begin
                CsN    = 4'b1110;
                CaHead = {4'b0, Cmd.BankGroup, Cmd.Bank, 1'b1, 5'b01101};
                CaTail = {2'b0, !Cmd.Partial, 3'b0, Cmd.Column, 2'b00};
            end
            CMD_REF:
            begin
                CsN    = 4'b1110;
                CaHead = 14'h0013;
            end
            CMD_MRW:
            begin
                CsN    = 4'b1110;
                CaHead = {1'b0, Cmd.MrAddr, 5'b00101};
                CaTail = {6'b0, Cmd.Op};
            end
            CMD_MPC:
            begin
                CsN    = 4'b0000;
                CaHead = {1'b0, Cmd.Op, 5'b01111};
                CaTail = {1'b0, Cmd.Op, 5'b01111};
                IsMpc  = 1'b1;
            end
            CMD_NOP:
            begin
                CsN = 4'b0000;
            end
            default:
            begin
                CsN = 4'b1111;
            end
        endcase
        if (DevCsLow)
        begin
            CsN    = 4'b0000;
            CaHead = '1;
            CaTail = '1;
            IsMpc  = 1'b0;
        end
        Ca = {CaTail, CaTail, CaHead, CaHead};
    end

    // Delays the command and the device pins by the first of two clocks.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            ResetNStage <= 1'b0;
            CsNStage    <= '0;
            CaStage     <= '1;
            MpcStage    <= 1'b0;
        end
        else
        begin
            ResetNStage <= DevResetN;
            CsNStage    <= CsN;
            CaStage     <= Ca;
            MpcStage    <= IsMpc;
        end
    end

    // Drives the command port and adds the setup and hold clocks of an MPC.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            DfiResetN <= 1'b0;
            DfiCsN    <= '0;
            DfiCa     <= '1;
            MpcLow    <= 1'b0;
        end
        else
        begin
            DfiResetN <= ResetNStage;
            MpcLow    <= MpcStage;
            if (IsMpc)
            begin
                DfiCsN <= 4'b1111;
                DfiCa  <= Ca;
            end
            else if (MpcLow)
            begin
                DfiCsN <= 4'b1111;
            end
            else
            begin
                DfiCsN <= CsNStage;
                DfiCa  <= CaStage;
            end
        end
    end

    // Holds the block of the last WRITE until both words have left.
    always_ff @(posedge DfiClk)
    begin
        if (SchedCmd.Cmd == CMD_WR)
        begin
            BlockData <= SchedData;
            BlockStrb <= SchedStrb;
        end
    end

    // Times the two write words from the WRITE and drives them.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            WrShift   <= '0;
            DfiWrEn   <= 1'b0;
            DfiWrData <= '0;
            DfiWrMask <= '0;
        end
        else
        begin
            WrShift   <= {WrShift[5:0], SchedCmd.Cmd == CMD_WR};
            DfiWrEn   <= 1'b0;
            DfiWrData <= '0;
            DfiWrMask <= '0;
            if (WrShift[5])
            begin
                DfiWrEn   <= 1'b1;
                DfiWrData <= BlockData[127:0];
                DfiWrMask <= BlockStrb[15:0];
            end
            else if (WrShift[6])
            begin
                DfiWrEn   <= 1'b1;
                DfiWrData <= BlockData[255:128];
                DfiWrMask <= BlockStrb[31:16];
            end
        end
    end

    // Pairs the read words and pulses the write enable after the second word.
    always_ff @(posedge DfiClk or negedge DfiRst)
    begin
        if (!DfiRst)
        begin
            RdHalf  <= 1'b0;
            RspWrEn <= 1'b0;
        end
        else
        begin
            RspWrEn <= DfiRdValid && RdHalf;
            if (DfiRdValid)
            begin
                RdHalf <= !RdHalf;
            end
        end
    end

    // Collects the two read words into one block.
    always_ff @(posedge DfiClk)
    begin
        if (DfiRdValid)
        begin
            if (RdHalf)
            begin
                RspData[255:128] <= DfiRdData;
            end
            else
            begin
                RspData[127:0] <= DfiRdData;
            end
        end
    end

endmodule

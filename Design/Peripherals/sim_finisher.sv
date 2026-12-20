import shared_pkg::*;

// Instantiated in riscv_soc as Finisher.
module sim_finisher
#(
    parameter int OFF_W = 12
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

    output logic                SimFinish,
    output logic                SimPass,
    output logic [15:0]         SimCode
);

    localparam logic [15:0] FINISH_PASS = 16'h5555;
    localparam logic [15:0] FINISH_FAIL = 16'h3333;

    // Ties the read data to zero and the APB response to ready without error.
    always_comb
    begin
        PRData  = '0;
        PReady  = 1'b1;
        PSlvErr = 1'b0;
    end

    logic [15:0] Command;
    logic [15:0] ExitCode;
    logic        FinishWrite;
    logic        IsPass;
    logic        IsFail;

    // Decodes a full-word write of the pass or fail command and its exit code.
    always_comb
    begin
        Command     = PWData[15:0];
        ExitCode    = PWData[31:16];
        FinishWrite = PSel && PEnable && PWrite && (PAddr == '0) && (PStrb == 4'hF);
        IsPass      = FinishWrite && (Command == FINISH_PASS);
        IsFail      = FinishWrite && (Command == FINISH_FAIL);
    end

    // Registers the SimFinish flag one cycle after a pass or fail command.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            SimFinish <= 1'b0;
        end
        else
        begin
            SimFinish <= IsPass || IsFail;
        end
    end

    // Latches the pass flag and the exit code without reset, read only behind SimFinish.
    always_ff @(posedge clk)
    begin
        if (IsPass || IsFail)
        begin
            SimPass <= IsPass;
            if (IsFail)
                SimCode <= ExitCode;
            else
                SimCode <= 16'h0000;
        end
    end

endmodule

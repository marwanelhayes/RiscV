// =============================================================================
// sim_finisher.sv
// -----------------------------------------------------------------------------
// Test finisher (QEMU sifive_test / sifive,test0) behind an APB4 slave port.
// A full 32-bit write at offset 0 ends the simulation:
//   low 16 bits 0x5555 -> SimFinish pulse, SimPass
//   low 16 bits 0x3333 -> SimFinish pulse, !SimPass, SimCode = PWData[31:16]
//   any other value, offset or partial write is ignored. Reads return 0.
// SimPass / SimCode hold their value after the pulse (0 / 0 on a pass).
// The bench stops on SimFinish; the pins stay unused on an FPGA.
//
// Responsibilities:
//   - decode the finisher write, pulse SimFinish for one cycle
// =============================================================================
import shared_pkg::*;

module sim_finisher
#(
    parameter int OFF_W = 12                    // 4 KiB window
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

    // ─── Bench ────────────────────────────────────────────────────────────────
    output logic                SimFinish,      // one-cycle pulse
    output logic                SimPass,
    output logic [15:0]         SimCode         // exit code of a failing run
);

    localparam logic [15:0] FINISH_PASS = 16'h5555;
    localparam logic [15:0] FINISH_FAIL = 16'h3333;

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

    always_comb
    begin
        Command     = PWData[15:0];
        ExitCode    = PWData[31:16];
        FinishWrite = PSel && PEnable && PWrite && (PAddr == '0) && (PStrb == 4'hF);
        IsPass      = FinishWrite && (Command == FINISH_PASS);
        IsFail      = FinishWrite && (Command == FINISH_FAIL);
    end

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

    // Payload: read only behind SimFinish (no reset)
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

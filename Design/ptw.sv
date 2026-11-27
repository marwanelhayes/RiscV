// =============================================================================
// ptw.sv
// -----------------------------------------------------------------------------
// Sv32 page-table walker shared by the instruction and data TLBs (Svade).
//
// Responsibilities:
//   - Take one TLB miss at a time (the data side wins over the instruction
//     side) and walk the two-level table, one PTE read per level
//   - Read each PTE through the D-cache CPU port; a PTE address that fails
//     PMA/PMP (PtwAddrFault) is not read and ends the walk with an access fault
//   - Apply the structural rules of the translation process: invalid PTE,
//     R=0 with W=1, non-leaf at level 0, non-leaf with D/A/U set, misaligned
//     megapage
//   - Refill the requesting TLB with the raw leaf (permission, U/SUM/MXR and
//     A/D checks happen in the TLB lookup); PTEs are never written
//   - Hold a walk fault (page or access) until the requester clears it
//
// Sv32 only. The caller must not request a walk for a side whose fault is held.
// =============================================================================
import shared_pkg::*;

module ptw
#(
    parameter int DATA_WIDTH = 32                   // XLEN; only VA[31:0] is used
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,                                      // Active-low async

    // ── TLB miss requests ───────────────────────────────────────────────────────
    input  logic ReqI,                              // ITLB miss
    input  logic ReqD,                              // DTLB miss (wins over ReqI)
    input  logic [DATA_WIDTH-1:0] VAddrI,           // ITLB miss address
    input  logic [DATA_WIDTH-1:0] VAddrD,           // DTLB miss address
    input  logic [21:0] SatpPpn,                    // Root page table PPN

    // ── PTE read on the D-cache CPU port ────────────────────────────────────────
    output logic PtwReadEn,                         // PTE read request
    output logic [33:0] PtwAddr,                    // PTE physical address
    input  logic PtwAddrFault,                      // PtwAddr fails PMA/PMP: nothing is read
    input  logic PtwReadDone,                       // PTE read data valid
    input  logic [31:0] PtwReadData,                // PTE

    // ── TLB refill ──────────────────────────────────────────────────────────────
    output logic RefillI,                           // Refill the ITLB (one-cycle pulse)
    output logic RefillD,                           // Refill the DTLB (one-cycle pulse)
    output logic [19:0] RefillVPN,                  // Refill virtual page number
    output logic [21:0] RefillPPN,                  // Refill physical page number
    output logic RefillMega,                        // Refill is a 4 MiB megapage
    output logic [5:0] RefillFlags,                 // Refill {D, A, U, X, W, R}

    // ── Walk faults ─────────────────────────────────────────────────────────────
    output logic FaultI,                            // Held ITLB walk fault
    output logic FaultAccI,                         // ... is an access fault (else page fault)
    output logic FaultD,                            // Held DTLB walk fault
    output logic FaultAccD,                         // ... is an access fault (else page fault)
    input  logic FaultClearI,                       // Requester consumed FaultI
    input  logic FaultClearD,                       // Requester consumed FaultD

    // ── Status ──────────────────────────────────────────────────────────────────
    output logic PTWBusy                            // Walk in progress or a request pending
);

    // ─── State ─────────────────────────────────────────────────────────────────
    typedef enum logic {PTW_IDLE, PTW_READ} ptw_state_t;

    ptw_state_t State;
    logic ForI;                                     // Walk serves the ITLB
    logic [31:0] VA;                                // Address being translated
    logic Level;                                    // 1: root table, 0: leaf table
    logic [21:0] Base;                              // PPN of the table being read

    // ─── PTE evaluation (steps 3-5 of the translation process) ────────────────
    logic Evaluate, Invalid, Pointer, Descend, Leaf, WalkFault;

    assign Evaluate  = (State == PTW_READ) && !PtwAddrFault && PtwReadDone;
    assign Invalid   = !PtwReadData[0] || (!PtwReadData[1] && PtwReadData[2]); // Invalid PTE or R=0 with W=1
    assign Pointer   = !PtwReadData[1] && !PtwReadData[3]; // Non-leaf PTE (R=0, X=0)
    assign Descend   = Evaluate && !Invalid && Pointer && Level && !(PtwReadData[7] || PtwReadData[6] || PtwReadData[4]);
    assign Leaf      = Evaluate && !Invalid && !Pointer && !(Level && (PtwReadData[19:10] != '0));
    assign WalkFault = ((State == PTW_READ) && PtwAddrFault) || (Evaluate && !Descend && !Leaf);

    // ─── Outputs ───────────────────────────────────────────────────────────────
    assign PtwAddr     = {Base, (Level ? VA[31:22] : VA[21:12]), 2'b00};
    assign PtwReadEn   = (State == PTW_READ) && !PtwAddrFault;
    assign RefillI     = Leaf && ForI;
    assign RefillD     = Leaf && !ForI;
    assign RefillVPN   = VA[31:12];
    assign RefillPPN   = PtwReadData[31:10];
    assign RefillMega  = Level;
    assign RefillFlags = {PtwReadData[7], PtwReadData[6], PtwReadData[4], PtwReadData[3], PtwReadData[2], PtwReadData[1]};
    assign PTWBusy     = (State == PTW_READ) || ReqI || ReqD;

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State     <= PTW_IDLE;
            ForI      <= 1'b0;
            VA        <= '0;
            Level     <= 1'b0;
            Base      <= '0;
            FaultI    <= 1'b0;
            FaultAccI <= 1'b0;
            FaultD    <= 1'b0;
            FaultAccD <= 1'b0;
        end
        else
        begin
            if (State == PTW_IDLE)
            begin
                if (ReqD || ReqI)
                begin
                    State <= PTW_READ;
                    ForI  <= !ReqD;
                    VA    <= ReqD ? VAddrD[31:0] : VAddrI[31:0];
                    Level <= 1'b1;
                    Base  <= SatpPpn;
                end
            end
            else if (Descend)
            begin
                Base  <= PtwReadData[31:10];
                Level <= 1'b0;
            end
            else if (Leaf || WalkFault)
            begin
                State <= PTW_IDLE;
            end

            if (WalkFault && ForI)
            begin
                FaultI    <= 1'b1;
                FaultAccI <= PtwAddrFault;
            end
            else if (FaultClearI)
            begin
                FaultI    <= 1'b0;
                FaultAccI <= 1'b0;
            end

            if (WalkFault && !ForI)
            begin
                FaultD    <= 1'b1;
                FaultAccD <= PtwAddrFault;
            end
            else if (FaultClearD)
            begin
                FaultD    <= 1'b0;
                FaultAccD <= 1'b0;
            end
        end
    end

endmodule

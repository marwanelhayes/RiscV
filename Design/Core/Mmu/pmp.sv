// =============================================================================
// pmp.sv
// -----------------------------------------------------------------------------
// Check one naturally aligned physical access against the PMP entries.
//
// Responsibilities:
//   - Select the lowest-index entry touching any 4-byte granule of the access
//   - Require full coverage and apply its mode, lock and access permissions
// =============================================================================
import shared_pkg::*;
`include "csr_defs.sv"

module pmp
#(
    parameter int DATA_WIDTH = 32,
    parameter int ENTRIES    = 16,
    parameter int ADDR_W     = 32 // pmpaddr width: PA[PA_W-1:2], 32 / 54
)
(
    input  logic       [ADDR_W+1:0] PAddr,
    input  logic                    Double,
    input  logic                    IsFetch,
    input  logic                    IsStore,
    input  priv_mode_t              Mode,
    input  logic       [7:0]        PmpCfg  [ENTRIES],
    input  logic       [ADDR_W-1:0] PmpAddr [ENTRIES],
    output logic                    Allow
);

    localparam int PA_W   = ADDR_W + 2;              // physical address width: 34 / 56

    logic [ADDR_W-1:0]  First, Last;
    logic [ENTRIES-1:0] Lo, Hi;
    logic               AccessOk; // the matching entry's R/W/X bit for this access

    // pmpcfg fields of every entry (Priv §3.7.1)
    logic [ENTRIES-1:0] CfgLock, CfgExec, CfgWrite, CfgRead;
    pmp_address_matching_mode_t CfgMatch [ENTRIES];

    always_comb
    begin
        for (int i = 0; i < ENTRIES; i++)
        begin
            CfgLock[i]  = PmpCfg[i][`PMP_L];
            CfgMatch[i] = pmp_address_matching_mode_t'(PmpCfg[i][`PMP_AE:`PMP_AS]);
            CfgExec[i]  = PmpCfg[i][`PMP_X];
            CfgWrite[i] = PmpCfg[i][`PMP_W];
            CfgRead[i]  = PmpCfg[i][`PMP_R];
        end
    end

    function automatic logic matches_granule(int i, logic [ADDR_W-1:0] g);
        logic [ADDR_W-1:0] Bottom;      // TOR lower bound: the previous entry's address, 0 for entry 0
        Bottom = '0;
        if (i != 0)
            Bottom = PmpAddr[i-1];
        case (CfgMatch[i])
            TOR:   return (Bottom <= g) && (g < PmpAddr[i]);
            NA4:   return g == PmpAddr[i];
            NAPOT: return ((g ^ PmpAddr[i]) & ~(PmpAddr[i] ^ (PmpAddr[i] + 1'b1))) == '0;
            default:    return 1'b0;
        endcase
    endfunction

    always_comb
    begin
        AccessOk = 1'b0;
        Allow = (Mode == MachineMode);
        First = ADDR_W'(PAddr >> 2);    // granule index; the access is naturally aligned
        Last = First | ADDR_W'(DATA_WIDTH == 64 && Double);
        for (int i = ENTRIES-1; i >= 0; i--)
        begin
            Lo[i] = matches_granule(i, First);
            Hi[i] = matches_granule(i, Last);
            if (IsFetch)
                AccessOk = CfgExec[i];
            else if (IsStore)
                AccessOk = CfgWrite[i];
            else
                AccessOk = CfgRead[i];
            if (Lo[i] || Hi[i])
                Allow = Lo[i] && Hi[i] && ((Mode == MachineMode && !CfgLock[i]) || AccessOk);
        end
    end

endmodule

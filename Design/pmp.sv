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
    parameter int ENTRIES = PMP_ENTRIES
)
(
    input logic [PMP_PA_W-1:0] PAddr,
    input logic Double,
    input logic IsFetch,
    input logic IsStore,
    input priv_mode_t Mode,
    input logic [7:0] PmpCfg [ENTRIES],
    input logic [PMP_ADDR_W-1:0] PmpAddr [ENTRIES],
    output logic Allow
);

    logic [PMP_ADDR_W-1:0] First, Last;
    logic [ENTRIES-1:0] Lo, Hi;

    function automatic logic matches_granule(int i, logic [PMP_ADDR_W-1:0] g);
        case (PmpCfg[i][`PMP_AE:`PMP_AS])
            `PMP_TOR:   return ((i == 0 ? '0 : PmpAddr[i-1]) <= g) && (g < PmpAddr[i]);
            `PMP_NA4:   return g == PmpAddr[i];
            `PMP_NAPOT: return ((g ^ PmpAddr[i]) & ~(PmpAddr[i] ^ (PmpAddr[i] + 1'b1))) == '0;
            default:    return 1'b0;
        endcase
    endfunction

    always_comb
    begin
        Allow = (Mode == MachineMode);
        First = PAddr[PMP_PA_W-1:2];
        Last = First | PMP_ADDR_W'(DATA_WIDTH == 64 && Double);
        for (int i = ENTRIES-1; i >= 0; i--)
        begin
            Lo[i] = matches_granule(i, First);
            Hi[i] = matches_granule(i, Last);
            if (Lo[i] || Hi[i])
                Allow = Lo[i] && Hi[i] &&
                        ((Mode == MachineMode && !PmpCfg[i][`PMP_L]) ||
                         (IsFetch ? PmpCfg[i][`PMP_X] : IsStore ? PmpCfg[i][`PMP_W] : PmpCfg[i][`PMP_R]));
        end
    end

endmodule

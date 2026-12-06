// =============================================================================
// pmp.sv
// -----------------------------------------------------------------------------
// Check one physical access (up to three 4-byte granules) against the PMP entries.
//
// Responsibilities:
//   - Select the lowest-index entry touching any 4-byte granule of the access
//   - Require full coverage and apply its mode, lock and access permissions
//     (Priv §3.7.1.3); a misaligned access split into parts is checked part by part
// =============================================================================
import shared_pkg::*;
`include "csr_defs.sv"

module pmp
#(
    parameter int ENTRIES = 16,
    parameter int ADDR_W  = 32                     // pmpaddr width: PA[PA_W-1:2], 32 / 54
)
(
    input logic [ADDR_W+1:0] PAddr,
    input logic [1:0] ExtraGrains,                 // granules after the first one the access touches (0-2)
    input logic IsFetch,
    input logic IsStore,
    input priv_mode_t Mode,
    input logic [7:0] PmpCfg [ENTRIES],
    input logic [ADDR_W-1:0] PmpAddr [ENTRIES],
    output logic Allow
);

    localparam int PA_W   = ADDR_W + 2;              // physical address width: 34 / 56

    logic [ADDR_W:0] First, Mid, Last;          // granule indices, one bit wider: an access past the top of
                                                // the physical address space matches no entry (no wrap to 0)
    logic [ENTRIES-1:0] Lo, Md, Hi;
    logic               AccessOk;           // the matching entry's R/W/X bit for this access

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

    function automatic logic matches_granule(int i, logic [ADDR_W:0] g);
        logic [ADDR_W:0] Bottom;        // TOR lower bound: the previous entry's address, 0 for entry 0
        logic [ADDR_W:0] Top;           // this entry's address
        Bottom = '0;
        if (i != 0)
            Bottom = {1'b0, PmpAddr[i-1]};
        Top = {1'b0, PmpAddr[i]};
        case (CfgMatch[i])
            TOR:   return (Bottom <= g) && (g < Top);
            NA4:   return g == Top;
            NAPOT: return ((g ^ Top) & ~(Top ^ (Top + 1'b1))) == '0;
            default:    return 1'b0;
        endcase
    endfunction

    always_comb
    begin
        AccessOk = 1'b0;
        Allow = (Mode == MachineMode);
        First = (ADDR_W+1)'(PAddr >> 2);    // granule index
        Last = First + (ADDR_W+1)'(ExtraGrains);
        if (ExtraGrains == 2'd0)
        begin
            Mid = First;
        end
        else
        begin
            Mid = First + (ADDR_W+1)'(1);
        end
        for (int i = ENTRIES-1; i >= 0; i--)
        begin
            Lo[i] = matches_granule(i, First);
            Md[i] = matches_granule(i, Mid);
            Hi[i] = matches_granule(i, Last);
            if (IsFetch)
                AccessOk = CfgExec[i];
            else if (IsStore)
                AccessOk = CfgWrite[i];
            else
                AccessOk = CfgRead[i];
            if (Lo[i] || Md[i] || Hi[i])
                Allow = Lo[i] && Md[i] && Hi[i] && ((Mode == MachineMode && !CfgLock[i]) || AccessOk);
        end
    end

endmodule

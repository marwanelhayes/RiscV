import shared_pkg::*;
`include "../Csr/csr_defs.sv"

// Instantiated in fetch_stage as FetchPmp, in memory_stage as DataPmp and in pmp_top as DUT.
module pmp
#(
    parameter int ENTRIES = 16,
    parameter int ADDR_W  = 32
)
(
    input logic [ADDR_W+1:0] PAddr,
    input logic [1:0] ExtraGrains,
    input logic IsFetch,
    input logic IsStore,
    input priv_mode_t Mode,
    input logic [7:0] PmpCfg [ENTRIES],
    input logic [ADDR_W-1:0] PmpAddr [ENTRIES],
    input logic [ADDR_W:0] PmpNapotMask [ENTRIES],
    output logic Allow
);

    logic [ADDR_W:0] First, Mid, Last;
    logic [ENTRIES-1:0] Lo, Md, Hi;
    logic               AccessOk;

    logic [ENTRIES-1:0] CfgLock, CfgExec, CfgWrite, CfgRead;
    pmp_address_matching_mode_t CfgMatch [ENTRIES];

    // Splits each PMP config byte into its lock, match mode and X, W and R fields.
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

    // Returns whether the PMP entry matches a 4-byte granule by its TOR, NA4 or NAPOT range.
    function automatic logic matches_granule(int i, logic [ADDR_W:0] g);
        logic [ADDR_W:0] Bottom;
        logic [ADDR_W:0] Top;
        Bottom = '0;
        if (i != 0)
            Bottom = {1'b0, PmpAddr[i-1]};
        Top = {1'b0, PmpAddr[i]};
        // Selects the TOR, NA4 or NAPOT address match rule of the entry.
        case (CfgMatch[i])
            TOR:   return (Bottom <= g) && (g < Top);
            NA4:   return g == Top;
            NAPOT: return ((g ^ Top) & PmpNapotMask[i]) == '0;
            default:    return 1'b0;
        endcase
    endfunction

    // Checks every granule of the access against the PMP entries and grants access to the lowest-numbered matching entry.
    always_comb
    begin
        AccessOk = 1'b0;
        Allow = (Mode == MachineMode);
        First = (ADDR_W+1)'(PAddr >> 2);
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

import shared_pkg::*;
import uvm_pkg::*;

// Used by pmp_top and risc_top via bind.
module pmp_sva #(parameter int ENTRIES = PMP_ENTRIES)
(
    input logic [PMP_PA_W-1:0] PAddr,
    input logic [1:0] ExtraGrains,
    input logic IsFetch, IsStore,
    input priv_mode_t Mode,
    input logic [7:0] PmpCfg [ENTRIES],
    input logic [PMP_ADDR_W-1:0] PmpAddr [ENTRIES],
    input logic Allow
);

    int Winner;
    bit Partial, MidOutside, InputsKnown;

    // Computes the lowest entry that matches the access, using the granule ranges.
    always_comb
    begin
        longint unsigned first, mid, last, lo, hi, span;
        Winner = -1;
        Partial = 0;
        MidOutside = 0;
        InputsKnown = !$isunknown({PAddr, ExtraGrains, IsFetch, IsStore, Mode});
        first = PAddr[PMP_PA_W-1:2];
        last = first + ExtraGrains;
        if (ExtraGrains == 2'd0)
            mid = first;
        else
            mid = first + 1;
        for (int i = 0; i < ENTRIES; i++)
        begin
            InputsKnown &= !$isunknown({PmpCfg[i], PmpAddr[i]});
            lo = PmpAddr[i];
            hi = lo;
            // Computes the granule range of entry i from its address-matching mode.
            case (PmpCfg[i][4:3])
                1: lo = (i == 0) ? 0 : PmpAddr[i-1];
                2: hi = lo + 1;
                3:
                begin
                    span = 2;
                    for (int b = 0; b < PMP_ADDR_W && PmpAddr[i][b]; b++)
                        span <<= 1;
                    lo = (lo / span) * span;
                    hi = lo + span;
                end
                default: ;
            endcase
            if (Winner == -1 && lo < hi && first < hi && last >= lo)
            begin
                Winner = i;
                Partial = first < lo || last >= hi;
                MidOutside = (ExtraGrains == 2'd2) && !(lo <= mid && mid < hi);
            end
        end
    end

    // Checks the allow decision against the reference model whenever the inputs are known.
    always_comb
        if (InputsKnown)
        begin
            // The decision must be known whenever the inputs are known.
            a_known: assert final (!$isunknown(Allow))
                else uvm_report_error("SVA_PMP", "Unknown decision for known inputs");
            // Cover: a decision for known inputs.
            a_known_cover: cover final (!$isunknown(Allow));
            // An unmatched M-mode access must be allowed.
            a_m_nomatch_allow: assert final ((Winner < 0 && Mode == MachineMode) -> Allow)
                else uvm_report_error("SVA_PMP", "Unmatched M-mode access denied");
            // Cover: an unmatched M-mode access is allowed.
            a_m_nomatch_allow_cover: cover final (Winner < 0 && Mode == MachineMode && Allow);
            // An unmatched S-mode or U-mode access must be denied.
            a_su_nomatch_deny: assert final ((Winner < 0 && Mode != MachineMode) -> !Allow)
                else uvm_report_error("SVA_PMP", "Unmatched S/U-mode access allowed");
            // Cover: an unmatched S-mode or U-mode access is denied.
            a_su_nomatch_deny_cover: cover final (Winner < 0 && Mode != MachineMode && !Allow);
            // An access only partly covered by a matching entry must be denied.
            a_partial_deny: assert final (!Partial || !Allow)
                else uvm_report_error("SVA_PMP", "Partially covered access allowed");
            // Cover: a partly covered access is denied.
            a_partial_deny_cover: cover final (Partial && !Allow);
            // An access whose middle granule lies outside the matching entry must be denied.
            a_mid_deny: assert final (!MidOutside || !Allow)
                else uvm_report_error("SVA_PMP", "Middle granule outside the matching entry but access allowed");
            // Cover: a middle granule outside the entry denies the access.
            a_mid_deny_cover: cover final (MidOutside && !Allow);
        end

endmodule

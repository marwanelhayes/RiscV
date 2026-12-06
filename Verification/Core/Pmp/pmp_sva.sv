// =============================================================================
// pmp_sva.sv
// -----------------------------------------------------------------------------
// Decode the entries as half-open intervals in four-byte granules. The extra
// high bits hold the exclusive end of an all-memory NAPOT range. An access
// spans ExtraGrains+1 granules; the lowest entry touching any of them must
// contain all of them (Priv §3.7.1.3).
// =============================================================================
import shared_pkg::*;
import uvm_pkg::*;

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
            case (PmpCfg[i][4:3])
                1: lo = (i == 0) ? 0 : PmpAddr[i-1];       // TOR
                2: hi = lo + 1;                            // NA4
                3:
                begin
                    span = 2;                              // NAPOT starts at two granules
                    for (int b = 0; b < PMP_ADDR_W && PmpAddr[i][b]; b++)
                        span <<= 1;
                    lo = (lo / span) * span;
                    hi = lo + span;
                end
                default: ;                                 // OFF is empty
            endcase
            if (Winner == -1 && lo < hi && first < hi && last >= lo)
            begin
                Winner = i;
                Partial = first < lo || last >= hi;
                MidOutside = (ExtraGrains == 2'd2) && !(lo <= mid && mid < hi);
            end
        end
    end

    always_comb
        if (InputsKnown)
        begin
            a_known: assert final (!$isunknown(Allow))
                else uvm_report_error("SVA_PMP", "Unknown decision for known inputs");
            a_m_nomatch_allow: assert final ((Winner < 0 && Mode == MachineMode) -> Allow)
                else uvm_report_error("SVA_PMP", "Unmatched M-mode access denied");
            a_su_nomatch_deny: assert final ((Winner < 0 && Mode != MachineMode) -> !Allow)
                else uvm_report_error("SVA_PMP", "Unmatched S/U-mode access allowed");
            // The lowest entry touching any granule must contain every granule (Priv §3.7.1.3)
            a_partial_deny: assert final (!Partial || !Allow)
                else uvm_report_error("SVA_PMP", "Partially covered access allowed");
            a_mid_deny: assert final (!MidOutside || !Allow)
                else uvm_report_error("SVA_PMP", "Middle granule outside the matching entry but access allowed");
        end

endmodule

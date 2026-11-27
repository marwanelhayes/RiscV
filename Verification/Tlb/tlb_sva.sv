// =============================================================================
// tlb_sva.sv
// -----------------------------------------------------------------------------
// TLB assertions, bound by module type (tlb_top):
//   bind tlb tlb_sva #(.ENTRIES(ENTRIES)) TlbSva (.*);
// The hit vector, valid bits and entry storage are the DUT's internal signals,
// connected by name through the .* of the bind.
// Failures go through uvm_report_error so regress.sh counts them.
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module tlb_sva #(parameter int ENTRIES = 8) (
    input logic clk, rst,
    input logic RefillEn, FlushAll, TLBHit, PageFault,
    input logic [19:0] RefillVPN,
    input logic [ENTRIES-1:0] HitVec, Valid, Mega,
    input logic [ENTRIES-1:0][19:0] VPN,
    input logic [$clog2(ENTRIES)-1:0] Ptr
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    // Two valid entries can only both hit when their pages overlap (skipped SFENCE)
    function automatic bit overlap_free ();
        for (int i = 0; i < ENTRIES; i++)
            for (int j = i + 1; j < ENTRIES; j++)
                if (Valid[i] && Valid[j] && VPN[i][19:10] == VPN[j][19:10] &&
                    (Mega[i] || Mega[j] || VPN[i][9:0] == VPN[j][9:0]))
                    return 0;
        return 1;
    endfunction:overlap_free

    logic OverlapFree;              // a signal, so the property samples it with the rest
    always_comb OverlapFree = overlap_free();

    a_onehot0: assert property (OverlapFree |-> $onehot0(HitVec))
        else uvm_report_error("SVA_TLB", "more than one non-overlapping entry hit");
    a_onehot0_cover: cover property (OverlapFree && |HitVec);
    a_flush: assert property (FlushAll |=> !TLBHit)
        else uvm_report_error("SVA_TLB", "TLB hit right after FlushAll");
    a_flush_cover: cover property (FlushAll |=> !TLBHit);
    a_refill: assert property (RefillEn && !FlushAll |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN))
        else uvm_report_error("SVA_TLB", "refilled entry not valid with RefillVPN");
    a_refill_cover: cover property (RefillEn && !FlushAll |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN));
    a_ptr: assert property (RefillEn && !FlushAll |=> Ptr == $past(Ptr) + 1'b1)
        else uvm_report_error("SVA_TLB", "replacement pointer did not advance on refill");
    a_ptr_hold: assert property (!(RefillEn && !FlushAll) |=> $stable(Ptr))
        else uvm_report_error("SVA_TLB", "replacement pointer moved without a refill");
    a_known: assert property (!$isunknown({TLBHit, PageFault}))
        else uvm_report_error("SVA_TLB", "X on TLBHit/PageFault");
endmodule

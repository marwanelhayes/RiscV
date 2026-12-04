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
    input logic                                   clk, rst,
    input logic                                   RefillEn, FlushEn, FlushAnyVA, FlushAnyAsid, TLBHit, PageFault, VAFault,
    input vm_mode_t                               SatpMode,
    input logic     [MMU_VPN_W-1:0]               RefillVPN,
    input logic     [ENTRIES-1:0]                 HitVec, Valid, Global, FlushHit,
    input logic     [ENTRIES-1:0][2:0]            Level,
    input logic     [ENTRIES-1:0][MMU_ASID_W-1:0] Asid,
    input logic     [ENTRIES-1:0][MMU_VPN_W-1:0]  VPN,
    input logic     [$clog2(ENTRIES)-1:0]         Ptr
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    function automatic logic [MMU_VPN_W-1:0] low_mask (logic [2:0] level);
        return (MMU_VPN_W'(1) << (int'(level) * MMU_IDX_W)) - MMU_VPN_W'(1);
    endfunction:low_mask

    // Two valid entries can only both hit when one ASID selects both (equal ASIDs or a
    // global entry) and their pages overlap (skipped SFENCE)
    function automatic bit overlap_free ();
        for (int i = 0; i < ENTRIES; i++)
            for (int j = i + 1; j < ENTRIES; j++)
                if (Valid[i] && Valid[j] && (Global[i] || Global[j] || Asid[i] == Asid[j]) &&
                    (((VPN[i] ^ VPN[j]) & ~(low_mask(Level[i]) | low_mask(Level[j]))) == '0))
                    return 0;
        return 1;
    endfunction:overlap_free

    logic OverlapFree;              // a signal, so the property samples it with the rest
    always_comb OverlapFree = overlap_free();

    a_onehot0: assert property (OverlapFree |-> $onehot0(HitVec))
        else uvm_report_error("SVA_TLB", "more than one non-overlapping entry hit");
    a_onehot0_cover: cover property (OverlapFree && |HitVec);
    // An all-addresses, all-ASIDs flush leaves nothing to hit
    a_flush: assert property (FlushEn && FlushAnyVA && FlushAnyAsid |=> !TLBHit)
        else uvm_report_error("SVA_TLB", "TLB hit right after a full flush");
    a_flush_cover: cover property (FlushEn && FlushAnyVA && FlushAnyAsid |=> !TLBHit);
    // FlushEn wins over a refill: no write, no pointer move, only the flush changes Valid
    // (=== : an unwritten payload is X until its first refill)
    a_flush_wins: assert property (FlushEn && RefillEn |=> Ptr == $past(Ptr) && VPN[$past(Ptr)] === $past(VPN[Ptr]) &&
                                   Valid[$past(Ptr)] == ($past(Valid[Ptr]) && !$past(FlushHit[Ptr])))
        else uvm_report_error("SVA_TLB", "refill took effect in a FlushEn cycle");
    a_flush_wins_cover: cover property (FlushEn && RefillEn |=> Ptr == $past(Ptr) && VPN[$past(Ptr)] === $past(VPN[Ptr]) &&
                                        Valid[$past(Ptr)] == ($past(Valid[Ptr]) && !$past(FlushHit[Ptr])));
    a_refill: assert property (RefillEn && !FlushEn |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN))
        else uvm_report_error("SVA_TLB", "refilled entry not valid with RefillVPN");
    a_refill_cover: cover property (RefillEn && !FlushEn |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN));
    a_ptr: assert property (RefillEn && !FlushEn |=> Ptr == $past(Ptr) + 1'b1)
        else uvm_report_error("SVA_TLB", "replacement pointer did not advance on refill");
    a_ptr_hold: assert property (!(RefillEn && !FlushEn) |=> $stable(Ptr))
        else uvm_report_error("SVA_TLB", "replacement pointer moved without a refill");
    a_vafault_mode: assert property (VAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_TLB", "VAFault in Bare mode");
    a_vafault_mode_cover: cover property (VAFault && SatpMode != Bare);     // never fires on RV32 (VAFault is constant 0)
    a_known: assert property (!$isunknown({TLBHit, PageFault, VAFault}))
        else uvm_report_error("SVA_TLB", "X on TLBHit/PageFault/VAFault");
endmodule

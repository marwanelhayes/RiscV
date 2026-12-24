import uvm_pkg::*;
import shared_pkg::*;

// Used by risc_top and tlb_top via bind.
module tlb_sva #(parameter int ENTRIES = 8) (
    input logic clk, rst,
    input logic RefillEn, FlushEn, FlushAnyVA, FlushAnyAsid, TLBHit, PageFault, VAFault,
    input vm_mode_t SatpMode,
    input logic [MMU_VPN_W-1:0] RefillVPN, FlushVPN,
    input logic [ENTRIES-1:0] HitVec, Valid, Global, FlushHit,
    input logic [ENTRIES-1:0][2:0] Level,
    input logic [ENTRIES-1:0][MMU_ASID_W-1:0] Asid,
    input logic [ENTRIES-1:0][MMU_VPN_W-1:0] VPN,
    input logic [$clog2(ENTRIES)-1:0] Ptr
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Returns the mask of VPN bits below the level of an entry.
    function automatic logic [MMU_VPN_W-1:0] low_mask (logic [2:0] level);
        return (MMU_VPN_W'(1) << (int'(level) * MMU_IDX_W)) - MMU_VPN_W'(1);
    endfunction:low_mask

    // Returns true when no two valid entries can hit the same address and ASID.
    function automatic bit overlap_free ();
        for (int i = 0; i < ENTRIES; i++)
            for (int j = i + 1; j < ENTRIES; j++)
                if (Valid[i] && Valid[j] && (Global[i] || Global[j] || Asid[i] == Asid[j]) &&
                    (((VPN[i] ^ VPN[j]) & ~(low_mask(Level[i]) | low_mask(Level[j]))) == '0))
                    return 0;
        return 1;
    endfunction:overlap_free

    logic OverlapFree;
    // Computes the non-overlap flag from the valid entries.
    always_comb OverlapFree = overlap_free();

    // When entries do not overlap, at most one entry may hit.
    a_onehot0: assert property (OverlapFree |-> $onehot0(HitVec))
        else uvm_report_error("SVA_TLB", "more than one non-overlapping entry hit");
    // Cover: an address hits one entry when entries do not overlap.
    a_onehot0_cover: cover property (OverlapFree && |HitVec);
    // A full flush leaves no entry hit on the next cycle.
    a_flush: assert property (FlushEn && FlushAnyVA && FlushAnyAsid |=> !TLBHit)
        else uvm_report_error("SVA_TLB", "TLB hit right after a full flush");
    // Cover: a full flush followed by a lookup.
    a_flush_cover: cover property (FlushEn && FlushAnyVA && FlushAnyAsid |=> !TLBHit);
    // A flush overrides a refill in the same cycle.
    a_flush_wins: assert property (FlushEn && RefillEn |=> Ptr == $past(Ptr) && VPN[$past(Ptr)] === $past(VPN[Ptr]) &&
                                   Valid[$past(Ptr)] == ($past(Valid[Ptr]) && !$past(FlushHit[Ptr])))
        else uvm_report_error("SVA_TLB", "refill took effect in a FlushEn cycle");
    // Cover: a flush and a refill in the same cycle.
    a_flush_wins_cover: cover property (FlushEn && RefillEn |=> Ptr == $past(Ptr) && VPN[$past(Ptr)] === $past(VPN[Ptr]) &&
                                        Valid[$past(Ptr)] == ($past(Valid[Ptr]) && !$past(FlushHit[Ptr])));
    // A refill writes the entry at the replacement pointer.
    a_refill: assert property (RefillEn && !FlushEn |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN))
        else uvm_report_error("SVA_TLB", "refilled entry not valid with RefillVPN");
    // Cover: a refill writes an entry.
    a_refill_cover: cover property (RefillEn && !FlushEn |=> Valid[$past(Ptr)] && VPN[$past(Ptr)] == $past(RefillVPN));
    // The replacement pointer advances on each refill.
    a_ptr: assert property (RefillEn && !FlushEn |=> Ptr == $past(Ptr) + 1'b1)
        else uvm_report_error("SVA_TLB", "replacement pointer did not advance on refill");
    // Cover: the replacement pointer wraps to the first entry.
    a_ptr_cover: cover property (RefillEn && !FlushEn && (&Ptr) |=> Ptr == '0);
    // The replacement pointer holds without a refill.
    a_ptr_hold: assert property (!(RefillEn && !FlushEn) |=> $stable(Ptr))
        else uvm_report_error("SVA_TLB", "replacement pointer moved without a refill");
    // Cover: a non-zero replacement pointer holds without a refill.
    a_ptr_hold_cover: cover property (!(RefillEn && !FlushEn) && Ptr != '0 |=> $stable(Ptr));
    // A virtual-address fault requires translation to be enabled.
    a_vafault_mode: assert property (VAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_TLB", "VAFault in Bare mode");
    // Cover: a virtual-address fault with translation enabled.
    a_vafault_mode_cover: cover property (VAFault && SatpMode != Bare);
    // The TLB hit, page-fault and VA-fault outputs are never unknown.
    a_known: assert property (!$isunknown({TLBHit, PageFault, VAFault}))
        else uvm_report_error("SVA_TLB", "X on TLBHit/PageFault/VAFault");
    // Cover: the lookup outputs are known on a hit.
    a_known_cover: cover property (TLBHit && !$isunknown({PageFault, VAFault}));
    // An entry whose lookup faults on its flags stays valid until a flush.
    a_fault_keeps_entry: assert property (PageFault && !FlushEn |=> (Valid & $past(HitVec)) == $past(HitVec))
        else uvm_report_error("SVA_TLB", "a page fault removed the entry without a flush");
    // Cover: a page-fault entry stays valid.
    a_fault_keeps_entry_cover: cover property (PageFault && !FlushEn |=> (Valid & $past(HitVec)) == $past(HitVec));
    logic [ENTRIES-1:0] FlushInside;
    // Marks each superpage entry whose page holds the flush address while its low VPN bits differ from that address.
    always_comb
        for (int i = 0; i < ENTRIES; i++)
            FlushInside[i] = FlushEn && !FlushAnyVA && Valid[i] && (FlushAnyAsid || !Global[i]) &&
                             VPN[i] != FlushVPN && ((VPN[i] ^ FlushVPN) & ~low_mask(Level[i])) == '0;
    // A flush of any address inside a superpage removes the entry when the ASID rule selects it.
    a_flush_super: assert property (FlushAnyAsid && |FlushInside |=> (Valid & $past(FlushInside)) == '0)
        else uvm_report_error("SVA_TLB", "superpage entry survived a flush of an address inside it");
    // Cover: a flush address inside a superpage removes the entry.
    a_flush_super_cover: cover property (FlushAnyAsid && |FlushInside |=> (Valid & $past(FlushInside)) == '0);
endmodule

// =============================================================================
// tlb_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the TLB, written from the card, not the RTL.
//
// The model is an ENTRIES-deep array with its own round-robin pointer (the
// card's replacement policy), so hit/miss and the hit result are exact after
// any number of refills. Lookup, translation and the permission check follow
// Priv §12.3 / vm_ref_pkg. ASID/G hit rule, superpage PA and the SFENCE.VMA flush follow
// Priv §12.3.2 step 10 and §12.2.1; VAFault follows §12.4. Only when two valid entries match one address
// (software skipped an SFENCE) is the RTL's choice unspecified: any matching
// entry's result is accepted there, a miss or a hit with another result is not.
//
// The DUT is sequential: expected values come from the state before this
// cycle's refill/flush, which is then applied (emit before update).
// =============================================================================
package tlb_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import vm_ref_pkg::*;
    import tlb_item_pkg::*;

    typedef struct
    {
        bit [2:0]            level;
        bit                  is_global;
        bit [MMU_ASID_W-1:0] asid;
        bit [MMU_VPN_W-1:0]  vpn;
        bit [MMU_PPN_W-1:0]  ppn;
        bit [5:0]            flags;
    } page_t;

    class tlb_predictor extends base_predictor #(tlb_item);

        `uvm_component_utils(tlb_predictor)

        function new (string name = "tlb_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        tlb_item exp_clone , exp;

        page_t pages [TLB_ENTRIES];
        bit    valid [TLB_ENTRIES];
        int    ptr;             // next slot to replace

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = tlb_item::type_id::create("exp");
            clear();
        endfunction:build_phase

        function void clear ();
            foreach (valid[i])
                valid[i] = 0;
            ptr = 0;
        endfunction:clear

        // Low level*MMU_IDX_W VPN bits: the part a superpage passes through (Priv §12.3.2 step 10)
        function bit [MMU_VPN_W-1:0] low_bits (bit [2:0] level);
            bit [MMU_VPN_W-1:0] m;
            m = '0;
            for (int b = 0; b < int'(level) * MMU_IDX_W; b++)
                m[b] = 1'b1;
            return m;
        endfunction:low_bits

        function bit vpn_covers (page_t p, bit [MMU_VPN_W-1:0] v);
            return ((p.vpn ^ v) & ~low_bits(p.level)) == '0;
        endfunction:vpn_covers

        function bit [MMU_VPN_W-1:0] vpn_of (bit [FINAL_DATA_WIDTH-1:0] va);
            return va[MMU_VPN_W+11:12];
        endfunction:vpn_of

        // hit: Valid, ASID matches or Global, VPN matches below the entry's level
        function bit covers (page_t p, tlb_item t);
            return (p.is_global || p.asid == t.SatpAsid) && vpn_covers(p, vpn_of(t.VAddr));
        endfunction:covers

        function bit [MMU_PA_W-1:0] translate (page_t p, bit [FINAL_DATA_WIDTH-1:0] va);
            bit [MMU_PPN_W-1:0] ppn;
            bit [MMU_VPN_W-1:0] v;
            ppn = p.ppn;
            v   = vpn_of(va);
            for (int b = 0; b < int'(p.level) * MMU_IDX_W; b++)
                ppn[b] = v[b];
            return {ppn, va[11:0]};
        endfunction:translate

        function bit fault (page_t p, tlb_item t);
            return pte_check(p.flags[5:0], t.IsFetch, t.IsStore, t.Mode, t.Sum, t.Mxr);
        endfunction:fault

        // Priv §12.4: VA[63:va_bits-1] must all equal bit va_bits-1; only RV64 can break it
        function bit non_canonical (tlb_item t);
            int top;
            if (FINAL_DATA_WIDTH == 32 || t.SatpMode == Bare)
                return 0;
            top = vm_va_bits(t.SatpMode) - 1;
            for (int b = top + 1; b < FINAL_DATA_WIDTH; b++)
                if (t.VAddr[b] != t.VAddr[top])
                    return 1;
            return 0;
        endfunction:non_canonical

        virtual function void predict (tlb_item t);
            page_t cand [$];
            bit    accepted;

            foreach (pages[i])
                if (valid[i] && covers(pages[i], t))
                    cand.push_back(pages[i]);

            exp.TLBHit    = 0;
            exp.PAddr     = '0;
            exp.PageFault = 0;
            if (cand.size() > 0)
            begin
                exp.TLBHit    = 1;
                exp.PAddr     = translate(cand[0], t.VAddr);
                exp.PageFault = fault(cand[0], t);
            end
            if (cand.size() > 1)        // ambiguous: any matching entry's result is legal
            begin
                accepted = 0;
                foreach (cand[i])
                    if (translate(cand[i], t.VAddr) == t.PAddr && fault(cand[i], t) == t.PageFault)
                        accepted = 1;
                if (accepted && t.TLBHit === 1'b1)
                begin
                    exp.PAddr     = t.PAddr;
                    exp.PageFault = t.PageFault;
                end
            end
        endfunction:predict

        // SFENCE.VMA (Priv §12.2.1): per entry, VA part and ASID part must both select it;
        // an ASID-specific flush never removes a global entry. A flush drops a coincident
        // refill (and does not advance the pointer).
        virtual function void update (tlb_item t);
            if (!t.rst)
                clear();
            else if (t.FlushEn)
            begin
                foreach (pages[i])
                    if (valid[i] && (t.FlushAnyVA || vpn_covers(pages[i], vpn_of(t.FlushVA))) &&
                        (t.FlushAnyAsid || (!pages[i].is_global && pages[i].asid == t.FlushAsid)))
                        valid[i] = 0;
            end
            else if (t.RefillEn)
            begin
                pages[ptr].level  = t.RefillLevel;
                pages[ptr].is_global = t.RefillFlags[6];
                pages[ptr].asid   = t.RefillAsid;
                pages[ptr].vpn    = t.RefillVPN;
                pages[ptr].ppn    = t.RefillPPN;
                pages[ptr].flags  = t.RefillFlags[5:0];
                valid[ptr]        = 1;
                ptr               = (ptr + 1) % TLB_ENTRIES;
            end
        endfunction:update

        virtual function void write (tlb_item t);
            exp.copy_inputs(t);
            exp.VAFault = non_canonical(t);
            if (!t.rst)
            begin
                exp.TLBHit    = 0;      // async reset already cleared every Valid
                exp.PAddr     = '0;
                exp.PageFault = 0;
            end
            else
                predict(t);
            update(t);
            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields or type mismatches")
            else
                exp_port.write(exp_clone);
        endfunction:write

    endclass:tlb_predictor

endpackage:tlb_predictor_pkg

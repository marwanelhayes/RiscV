// =============================================================================
// tlb_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the TLB, written from the card, not the RTL.
//
// The model is an ENTRIES-deep array with its own round-robin pointer (the
// card's replacement policy), so hit/miss and the hit result are exact after
// any number of refills. Lookup, translation and the permission check follow
// Priv §12.3 / sv32_ref_pkg. Only when two valid entries match one address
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
    import sv32_ref_pkg::*;
    import tlb_item_pkg::*;

    typedef struct
    {
        bit [19:0] vpn;
        bit        mega;
        bit [21:0] ppn;
        bit [5:0]  flags;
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

        function bit covers_va (page_t p, bit [31:0] va);
            return (p.vpn[19:10] == va[31:22]) && (p.mega || p.vpn[9:0] == va[21:12]);
        endfunction:covers_va

        function bit [33:0] translate (page_t p, bit [31:0] va);
            return p.mega ? {p.ppn[21:10], va[21:12], va[11:0]} : {p.ppn, va[11:0]};
        endfunction:translate

        function bit fault (page_t p, tlb_item t);
            return pte_check(p.flags, t.IsFetch, t.IsStore, t.Mode, t.Sum, t.Mxr);
        endfunction:fault

        virtual function void predict (tlb_item t);
            page_t cand [$];
            bit    accepted;

            foreach (pages[i])
                if (valid[i] && covers_va(pages[i], t.VAddr))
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

        // A flush drops a coincident refill (and does not advance the pointer)
        virtual function void update (tlb_item t);
            if (!t.rst || t.FlushAll)
                clear();
            else if (t.RefillEn)
            begin
                pages[ptr].vpn   = t.RefillVPN;
                pages[ptr].mega  = t.RefillMega;
                pages[ptr].ppn   = t.RefillPPN;
                pages[ptr].flags = t.RefillFlags;
                valid[ptr]       = 1;
                ptr              = (ptr + 1) % TLB_ENTRIES;
            end
        endfunction:update

        virtual function void write (tlb_item t);
            exp.copy_inputs(t);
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

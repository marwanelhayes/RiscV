// =============================================================================
// tlb_seq_pkg.sv
// -----------------------------------------------------------------------------
// TLB sequences.
//
// tlb_seq     : 20000 fully random items from the small VPN pools.
// tlb_fill_seq: epochs of full flush, 2..12 distinct-top-chunk refills, then lookups of
//               the refilled pages (fills every entry; more than ENTRIES
//               refills exercises round-robin replacement).
// =============================================================================
package tlb_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // =========================================================================
    // tlb_seq: random TLB items
    // =========================================================================
    class tlb_seq extends base_seq #(tlb_item);

        `uvm_object_utils(tlb_seq)

        function new (string name = "tlb_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

    endclass:tlb_seq

    // =========================================================================
    // tlb_fill_seq: no overlapping refills, lookups hit the refilled pages
    // =========================================================================
    class tlb_fill_seq extends base_seq #(tlb_item);

        `uvm_object_utils(tlb_fill_seq)

        function new (string name = "tlb_fill_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        int unsigned                  step;        // item index inside the epoch
        int unsigned                  refills;     // refills this epoch
        bit          [MMU_IDX_W-1:0]  tops    [$]; // top VPN chunk of the refilled pages (never masked: distinct = no overlap)
        bit          [MMU_VPN_W-1:0]  vpn     [$];
        bit          [2:0]            level   [$];
        bit          [MMU_ASID_W-1:0] asid    [$];

        // Page of a refilled entry; superpage entries get random low VPN bits
        function bit [MMU_VPN_W-1:0] lookup_page (int pick);
            bit [MMU_VPN_W-1:0] mask;
            mask = (MMU_VPN_W'(1) << (int'(level[pick]) * MMU_IDX_W)) - 1;
            return (vpn[pick] & ~mask) | (MMU_VPN_W'($urandom) & mask);
        endfunction:lookup_page

        virtual function bit randomize_item ();
            bit                 ok;
            int                 pick;
            bit [MMU_VPN_W-1:0] page;

            item.VpnPool.constraint_mode(0);
            item.CanonVa.constraint_mode(0);
            if (step == 0)
            begin
                tops.delete();
                vpn.delete();
                level.delete();
                asid.delete();
                refills = $urandom_range(2, 12);
                ok = item.randomize() with {FlushEn == 1; FlushAnyVA == 1; FlushAnyAsid == 1; RefillEn == 0; rst == 1;};
            end
            else if (step <= refills)
            begin
                ok = item.randomize() with {FlushEn == 0; RefillEn == 1; rst == 1;
                                            !(RefillVPN[MMU_VPN_W-1 -: MMU_IDX_W] inside {tops});};
                tops.push_back(item.RefillVPN[MMU_VPN_W-1 -: MMU_IDX_W]);
                vpn.push_back(item.RefillVPN);
                level.push_back(item.RefillLevel);
                asid.push_back(item.RefillAsid);
            end
            else
            begin
                pick = $urandom_range(0, vpn.size() - 1);
                page = lookup_page(pick);
                if ($urandom_range(0, 2) != 0)  // mostly the entry's ASID, sometimes a pool ASID (mismatch or G)
                    ok = item.randomize() with {FlushEn == 0; RefillEn == 0; rst == 1; VAddr[MMU_VPN_W+11:12] == page;
                                                SatpAsid == asid[pick];};
                else
                    ok = item.randomize() with {FlushEn == 0; RefillEn == 0; rst == 1; VAddr[MMU_VPN_W+11:12] == page;};
            end
            step = (step == refills + 20) ? 0 : step + 1;
            return ok;
        endfunction:randomize_item

    endclass:tlb_fill_seq

endpackage:tlb_seq_pkg

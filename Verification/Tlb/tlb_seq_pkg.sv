// =============================================================================
// tlb_seq_pkg.sv
// -----------------------------------------------------------------------------
// TLB sequences.
//
// tlb_seq     : 20000 fully random items from the small VPN pools.
// tlb_fill_seq: epochs of flush, 2..12 distinct-VPN refills, then lookups of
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

        int unsigned step;                  // item index inside the epoch
        int unsigned refills;               // refills this epoch
        bit [9:0]    uppers [$];            // VPN[19:10] of the refilled pages
        bit [19:0]   vpn [$];
        bit          mega [$];

        virtual function bit randomize_item ();
            bit       ok;
            int       pick;
            bit [31:12] page;

            item.VpnPool.constraint_mode(0);
            if (step == 0)
            begin
                uppers.delete();
                vpn.delete();
                mega.delete();
                refills = $urandom_range(2, 12);
                ok = item.randomize() with {FlushAll == 1; RefillEn == 0; rst == 1;};
            end
            else if (step <= refills)
            begin
                ok = item.randomize() with {FlushAll == 0; RefillEn == 1; rst == 1;
                                            !(RefillVPN[19:10] inside {uppers});};
                uppers.push_back(item.RefillVPN[19:10]);
                vpn.push_back(item.RefillVPN);
                mega.push_back(item.RefillMega);
            end
            else
            begin
                pick = $urandom_range(0, vpn.size() - 1);
                page = mega[pick] ? {vpn[pick][19:10], 10'($urandom)} : vpn[pick];
                ok = item.randomize() with {FlushAll == 0; RefillEn == 0; rst == 1; VAddr[31:12] == page;};
            end
            step = (step == refills + 20) ? 0 : step + 1;
            return ok;
        endfunction:randomize_item

    endclass:tlb_fill_seq

endpackage:tlb_seq_pkg

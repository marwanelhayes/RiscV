// Used by tlb_test_pkg.
package tlb_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // Used by tlb_test_pkg.
    class tlb_seq extends base_seq #(tlb_item);

        `uvm_object_utils(tlb_seq)

        // Constructs the tlb_seq object and passes its name to the base class.
        function new (string name = "tlb_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

    endclass:tlb_seq

    // Used by tlb_test_pkg.
    class tlb_fill_seq extends base_seq #(tlb_item);

        `uvm_object_utils(tlb_fill_seq)

        // Constructs the tlb_fill_seq object and passes its name to the base class.
        function new (string name = "tlb_fill_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        int unsigned step;
        int unsigned refills;
        bit [MMU_IDX_W-1:0] tops [$];
        bit [MMU_VPN_W-1:0] vpn [$];
        bit [2:0]           level [$];
        bit [MMU_ASID_W-1:0] asid [$];

        // Returns a VPN inside the chosen page, with random low bits for superpages.
        function bit [MMU_VPN_W-1:0] lookup_page (int pick);
            bit [MMU_VPN_W-1:0] mask;
            mask = (MMU_VPN_W'(1) << (int'(level[pick]) * MMU_IDX_W)) - 1;
            return (vpn[pick] & ~mask) | (MMU_VPN_W'($urandom) & mask);
        endfunction:lookup_page

        // Randomizes one lookup, mostly drawn from the filled pages.
        virtual function bit randomize_item ();
            bit       ok;
            int       pick;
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
                if ($urandom_range(0, 2) != 0)
                    ok = item.randomize() with {FlushEn == 0; RefillEn == 0; rst == 1; VAddr[MMU_VPN_W+11:12] == page;
                                                SatpAsid == asid[pick];};
                else
                    ok = item.randomize() with {FlushEn == 0; RefillEn == 0; rst == 1; VAddr[MMU_VPN_W+11:12] == page;};
            end
            step = (step == refills + 20) ? 0 : step + 1;
            return ok;
        endfunction:randomize_item

    endclass:tlb_fill_seq

    // Used by tlb_test_pkg.
    class tlb_super_flush_seq extends base_seq #(tlb_item);

        `uvm_object_utils(tlb_super_flush_seq)

        // Constructs the tlb_super_flush_seq object and passes its name to the base class.
        function new (string name = "tlb_super_flush_seq");
            super.new(name);
        endfunction:new

        localparam bit [MMU_VPN_W-1:0] PAGE  = MMU_VPN_W'(64'h2A5A5A5A5A5A5A5A);
        localparam bit [MMU_ASID_W-1:0] ASID = 1;

        // Sends one cycle with the given refill, flush and lookup controls.
        task send (bit refill, bit flush, bit all, bit [MMU_VPN_W-1:0] page, bit [2:0] level, bit is_global, bit any_asid);
            start_item(item);
            if (!item.randomize() with {rst == 1; RefillEn == refill; FlushEn == flush; FlushAnyVA == all;
                                        FlushAnyAsid == any_asid; FlushAsid == ASID; SatpAsid == ASID; RefillAsid == ASID;
                                        RefillLevel == level; RefillFlags[6] == is_global; RefillVPN == page;
                                        VAddr[MMU_VPN_W+11:12] == page; FlushVA[MMU_VPN_W+11:12] == page;})
                `uvm_fatal(get_type_name(), "Cannot randomize superpage flush item")
            finish_item(item);
        endtask:send

        // Flushes one address inside, then one address outside, a page of each level, and looks the page up after each flush.
        virtual task body ();
            bit [MMU_VPN_W-1:0] low, inside_page, outside_page;
            item = tlb_item::type_id::create("item");
            item.VpnPool.constraint_mode(0);
            item.CanonVa.constraint_mode(0);
            item.FlagBias.constraint_mode(0);
            for (int level = 0; level <= TLB_MAX_LEVEL; level++)
                for (int k = 0; k < 4; k++)
                begin
                    low          = (MMU_VPN_W'(1) << (level * MMU_IDX_W)) - 1'b1;
                    inside_page  = PAGE ^ low;
                    outside_page = PAGE ^ (low + 1'b1);
                    send(0, 1, 1, PAGE, 0, 0, 1);
                    send(1, 0, 0, PAGE, 3'(level), k[0], 0);
                    send(0, 1, 0, outside_page, 0, 0, k[1]);
                    send(0, 0, 0, PAGE, 0, 0, 0);
                    send(0, 1, 0, inside_page, 0, 0, k[1]);
                    send(0, 0, 0, PAGE, 0, 0, 0);
                end
            `uvm_info("DIRECTED", "DIRECTED tlb_superpage_flush", UVM_LOW)
        endtask:body

    endclass:tlb_super_flush_seq

endpackage:tlb_seq_pkg

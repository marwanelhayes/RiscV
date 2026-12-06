// =============================================================================
// pmp_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// Cross each reachable match class with privilege, access, lock and winning
// index. Access width in granules is crossed with the decision, and the middle
// granule of a three-granule access with the winning entry (Priv §3.7.1.3).
// =============================================================================
package pmp_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import pmp_item_pkg::*;

    class pmp_subscriber extends uvm_subscriber #(pmp_item);

        `uvm_component_utils(pmp_subscriber)

        covergroup full_match with function sample (priv_mode_t mode, bit [1:0] a,
                                                    bit locked, bit [1:0] kind, int winner);
            Mode_cg:   coverpoint mode;
            A_cg:      coverpoint a { bins tor = {1}; bins na4 = {2}; bins napot = {3}; }
            Lock_cg:   coverpoint locked;
            Type_cg:   coverpoint kind { bins load = {0}; bins store = {1}; bins fetch = {2}; }
            Winner_cg: coverpoint winner { bins entry[] = {[0:PMP_ENTRIES-1]}; }
            Full_cx: cross Mode_cg, A_cg, Lock_cg, Type_cg, Winner_cg;
        endgroup:full_match

        covergroup partial_match with function sample (priv_mode_t mode, bit [1:0] a,
                                                       bit locked, bit store, int winner);
            Mode_cg:   coverpoint mode;
            A_cg:      coverpoint a { bins tor = {1}; bins na4 = {2}; bins napot = {3}; }
            Lock_cg:   coverpoint locked;
            Store_cg:  coverpoint store;
            Winner_cg: coverpoint winner { bins entry[] = {[0:PMP_ENTRIES-1]}; }
            Partial_cx: cross Mode_cg, A_cg, Lock_cg, Store_cg, Winner_cg;
        endgroup:partial_match

        covergroup no_match with function sample (priv_mode_t mode, bit [1:0] kind);
            Mode_cg: coverpoint mode;
            Type_cg: coverpoint kind { bins load = {0}; bins store = {1}; bins fetch = {2}; }
            Miss_cx: cross Mode_cg, Type_cg;
        endgroup:no_match

        covergroup ranges with function sample (bit equal_tor, bit reversed_tor, bit napot_all);
            EqualTOR_cg:    coverpoint equal_tor;
            ReversedTOR_cg: coverpoint reversed_tor;
            AllNAPOT_cg:    coverpoint napot_all;
        endgroup:ranges

        // One to three granules per access against the decision; a three-granule
        // access must deny when the middle granule is outside the winning entry.
        covergroup grains with function sample (bit [1:0] extra, bit allow, bit mid_outside);
            ExtraGrains_cg: coverpoint extra { bins one = {0}; bins two = {1}; bins three = {2}; }
            Allow_cg:       coverpoint allow { bins deny = {0}; bins allow = {1}; }
            Grains_x_Allow_cx: cross ExtraGrains_cg, Allow_cg;
            MidOutside_cg:  coverpoint mid_outside iff(extra == 2'd2) { bins in_entry = {0}; bins out_of_entry = {1}; }
        endgroup:grains

        function new (string name = "pmp_subscriber", uvm_component parent = null);
            super.new(name, parent);
            full_match = new();
            partial_match = new();
            no_match = new();
            ranges = new();
            grains = new();
        endfunction:new

        virtual function void write (T t);
            bit [1:0] kind;
            bit equal_tor, reversed_tor, napot_all;
            logic [PMP_ADDR_W-1:0] lower;
            kind = {t.IsFetch, t.IsStore};
            if (t.Winner < 0)
                no_match.sample(t.Mode, kind);
            else if (t.Partial)
                partial_match.sample(t.Mode, t.PmpCfg[t.Winner][4:3], t.PmpCfg[t.Winner][7], t.IsStore, t.Winner);
            else
                full_match.sample(t.Mode, t.PmpCfg[t.Winner][4:3], t.PmpCfg[t.Winner][7], kind, t.Winner);
            foreach (t.PmpCfg[i])
            begin
                lower = (i == 0) ? '0 : t.PmpAddr[i-1];
                if (t.PmpCfg[i][4:3] == 1)
                begin
                    equal_tor |= lower == t.PmpAddr[i];
                    reversed_tor |= lower > t.PmpAddr[i];
                end
                napot_all |= t.PmpCfg[i][4:3] == 3 && (&t.PmpAddr[i]);
            end
            ranges.sample(equal_tor, reversed_tor, napot_all);
            grains.sample(t.ExtraGrains, t.Allow, t.MidOutside);
        endfunction:write

    endclass:pmp_subscriber

endpackage:pmp_subscriber_pkg

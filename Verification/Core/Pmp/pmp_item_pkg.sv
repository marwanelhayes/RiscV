// Used by pmp_agent_pkg and pmp_driver_pkg and pmp_interface and pmp_monitor_pkg and pmp_predictor_pkg and pmp_scoreboard_pkg and pmp_seq_pkg and pmp_subscriber_pkg and pmp_test_pkg.
package pmp_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Used by pmp_agent_pkg and pmp_driver_pkg and pmp_interface and pmp_monitor_pkg and pmp_predictor_pkg and pmp_scoreboard_pkg and pmp_seq_pkg and pmp_subscriber_pkg.
    class pmp_item extends uvm_sequence_item;

        `uvm_object_utils(pmp_item)

        rand logic [PMP_PA_W-1:0] PAddr;
        rand logic [1:0] ExtraGrains;
        rand bit IsFetch, IsStore;
        rand priv_mode_t Mode;
        rand logic [7:0] PmpCfg [PMP_ENTRIES];
        rand logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];

        logic Allow;
        int Winner;
        bit Partial;
        bit MidOutside;

        constraint LegalAccess
        {
            !(IsFetch && IsStore);
            IsFetch -> ExtraGrains == 2'd0;
            ExtraGrains <= 2'd2;
            PAddr[1:0] == 0;
            foreach (PmpCfg[i])
            {
                PmpCfg[i][6:5] == 0;
                !PmpCfg[i][0] -> !PmpCfg[i][1];
            }
        }

        // Constructs the pmp_item object and passes its name to the base class.
        function new (string name = "pmp_item");
            super.new(name);
        endfunction:new

        // Formats the item fields as text.
        virtual function string convert2str();
            return $sformatf("pa=%h grains=%0d fetch=%b store=%b mode=%s winner=%0d partial=%b allow=%b cfg=%p addr=%p",
                             PAddr, ExtraGrains, IsFetch, IsStore, Mode.name(), Winner, Partial, Allow, PmpCfg, PmpAddr);
        endfunction:convert2str

        // Compares the item fields with another item and returns true when they match.
        virtual function bit do_compare (uvm_object rhs, uvm_comparer comparer);
            pmp_item other;
            if (!$cast(other, rhs))
                return 0;
            return super.do_compare(rhs, comparer) && Allow === other.Allow;
        endfunction:do_compare

        // Copies all item fields from another item.
        virtual function void do_copy (uvm_object rhs);
            pmp_item other;
            if (!$cast(other, rhs))
                `uvm_fatal(get_type_name(), "Expected a pmp_item")
            super.do_copy(rhs);
            PAddr = other.PAddr;
            ExtraGrains = other.ExtraGrains;
            IsFetch = other.IsFetch;
            IsStore = other.IsStore;
            Mode = other.Mode;
            PmpCfg = other.PmpCfg;
            PmpAddr = other.PmpAddr;
            Allow = other.Allow;
            Winner = other.Winner;
            Partial = other.Partial;
            MidOutside = other.MidOutside;
        endfunction:do_copy

    endclass:pmp_item

endpackage:pmp_item_pkg

// Used by apb_interface, apb_agent_pkg, apb_reg_adapter_pkg and the block item packages.
package apb_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Used by apb_agent as one APB transfer, and by the block items as their base class.
    class apb_item extends uvm_sequence_item;

        `uvm_object_utils(apb_item)

        // Constructs the item.
        function new (string name = "apb_item");
            super.new(name);
        endfunction:new

        rand logic        PWrite;
        rand logic [31:0] PAddr;
        rand logic [31:0] PWData;
        rand logic [3:0]  PStrb;
        logic             PAUser = 1'b0;
        rand int unsigned Gap;

        logic [31:0]      PRData;
        logic             PSlvErr;
        int unsigned      Waits;
        int unsigned      Idle;

        constraint GapProb       { Gap dist {0:=3, 1:=2, 2:=1, 3:=1}; }
        constraint ReadStrobeLow { !PWrite -> PStrb == 4'h0; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("PWrite=%0d PAddr=%08h PWData=%08h PStrb=%04b PAUser=%0d Gap=%0d PRData=%08h PSlvErr=%0d Waits=%0d Idle=%0d",
                             PWrite, PAddr, PWData, PStrb, PAUser, Gap, PRData, PSlvErr, Waits, Idle);
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            apb_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not an apb_item")
            PWrite = r.PWrite;
            PAddr = r.PAddr;
            PWData = r.PWData;
            PStrb = r.PStrb;
            PAUser = r.PAUser;
            Gap = r.Gap;
            PRData = r.PRData;
            PSlvErr = r.PSlvErr;
            Waits = r.Waits;
            Idle = r.Idle;
        endfunction:do_copy

    endclass:apb_item

endpackage:apb_item_pkg

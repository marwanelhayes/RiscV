// Used by axi_slave_interface, axi_slave_agent_pkg and the block virtual sequences.
package axi_slave_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Used by axi_slave_agent as one change of the memory behaviour: stall rate and error window.
    class axi_slave_item extends uvm_sequence_item;

        `uvm_object_utils(axi_slave_item)

        // Constructs the item.
        function new (string name = "axi_slave_item");
            super.new(name);
        endfunction:new

        rand int unsigned              StallPct;
        rand int unsigned              Cycles;
        rand bit                       ErrOn;
        rand bit [SOC_ADDR_WIDTH-1:0]  ErrBase;
        rand bit [SOC_ADDR_WIDTH-1:0]  ErrLast;
        rand axi_resp_t                ErrResp;

        constraint StallRange  { StallPct dist {0:=2, [1:50]:/4, [51:95]:/4}; }
        constraint CyclesRange { Cycles inside {[100:2000]}; }
        constraint ErrWindow   { ErrLast >= ErrBase; ErrResp inside {AXI_SLVERR, AXI_DECERR}; }
        constraint NoError     { soft ErrOn == 1'b0; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("StallPct=%0d Cycles=%0d ErrOn=%0d window=%08h..%08h %s", StallPct, Cycles, ErrOn, ErrBase, ErrLast, ErrResp.name());
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            axi_slave_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not an axi_slave_item")
            StallPct = r.StallPct;
            Cycles = r.Cycles;
            ErrOn = r.ErrOn;
            ErrBase = r.ErrBase;
            ErrLast = r.ErrLast;
            ErrResp = r.ErrResp;
        endfunction:do_copy

    endclass:axi_slave_item

endpackage:axi_slave_item_pkg

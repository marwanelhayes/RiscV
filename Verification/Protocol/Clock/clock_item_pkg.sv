// Used by clock_interface, clock_agent_pkg and base_vseq_pkg.
package clock_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Used by clock_agent and base_vseq as the reset pulse or idle time transaction.
    class clock_item extends uvm_sequence_item;

        `uvm_object_utils(clock_item)

        // Constructs the item.
        function new (string name = "clock_item");
            super.new(name);
        endfunction:new

        rand bit          rst = 1;
        rand int unsigned Cycles = 1;
        int unsigned      Ratio;
        bit               Async;
        int unsigned      Skew;

        constraint ShortPulse { Cycles inside {[1:4]}; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("rst=%0d Cycles=%0d Ratio=%0d Async=%0d Skew=%0d", rst, Cycles, Ratio, Async, Skew);
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            clock_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not a clock_item")
            rst = r.rst;
            Cycles = r.Cycles;
            Ratio = r.Ratio;
            Async = r.Async;
            Skew = r.Skew;
        endfunction:do_copy

    endclass:clock_item

endpackage:clock_item_pkg

// Used by irq_interface, irq_agent_pkg and the block virtual sequences.
package irq_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Used by irq_agent as one change of the interrupt lines: a level that stays, or a pulse that is withdrawn.
    class irq_item extends uvm_sequence_item;

        `uvm_object_utils(irq_item)

        // Constructs the item.
        function new (string name = "irq_item");
            super.new(name);
        endfunction:new

        rand logic [31:0] Lines;
        rand int unsigned Count;
        rand int unsigned Delay;
        rand int unsigned Hold;

        constraint CountProb   { Count dist {0:=1, 1:=3, [2:6]:/6}; }
        constraint LineCount   { $countones(Lines) == Count; solve Count before Lines; }
        constraint DelayProb   { Delay dist {0:=1, [1:8]:/3, [9:40]:/6}; }
        constraint HoldProb    { Hold dist {0:=6, 1:=1, [2:8]:/3}; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("Lines=%08h Delay=%0d Hold=%0d", Lines, Delay, Hold);
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            irq_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not an irq_item")
            Lines = r.Lines;
            Count = r.Count;
            Delay = r.Delay;
            Hold = r.Hold;
        endfunction:do_copy

    endclass:irq_item

endpackage:irq_item_pkg

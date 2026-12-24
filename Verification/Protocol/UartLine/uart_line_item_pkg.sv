// Used by uart_line_interface, uart_line_agent_pkg and the block virtual sequences.
package uart_line_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Used by uart_line_agent: a driven item is one received byte, a monitored item is one cycle with a byte on a line.
    class uart_line_item extends uvm_sequence_item;

        `uvm_object_utils(uart_line_item)

        // Constructs the item.
        function new (string name = "uart_line_item");
            super.new(name);
        endfunction:new

        rand logic [7:0]  RxByte;
        rand int unsigned Delay;
        logic             RxValid;
        logic [7:0]       TxByte;
        logic             TxValid;

        constraint DelayProb { Delay dist {0:=1, [1:50]:/9}; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("Delay=%0d RxValid=%0d RxByte=%02h TxValid=%0d TxByte=%02h", Delay, RxValid, RxByte, TxValid, TxByte);
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            uart_line_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not a uart_line_item")
            RxByte = r.RxByte;
            Delay = r.Delay;
            RxValid = r.RxValid;
            TxByte = r.TxByte;
            TxValid = r.TxValid;
        endfunction:do_copy

    endclass:uart_line_item

endpackage:uart_line_item_pkg

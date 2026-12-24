// Used by soc_interface and every SoC bench package.
package soc_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    typedef enum {EV_COMMIT, EV_TX, EV_SOFT, EV_TIMER, EV_MEXT, EV_SEXT, EV_UART, EV_RESET, EV_FINISH} soc_event_t;
    typedef enum {A_NONE, A_LOAD, A_STORE, A_AMO, A_LR, A_SC} soc_access_t;
    typedef enum {R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_DRAM, R_IO_HOLE, R_OUTSIDE} soc_region_t;

    localparam logic [63:0] REGION_BASE [6] = '{SOC_ROM_BASE, 64'(SOC_FINISHER_BASE), 64'(SOC_CLINT_BASE),
                                                64'(SOC_PLIC_BASE), 64'(SOC_UART_BASE), SOC_DRAM_BASE};
    localparam int REGION_LOG2 [6] = '{SOC_ROM_LOG2, SOC_FINISHER_LOG2, SOC_CLINT_LOG2, SOC_PLIC_LOG2, SOC_UART_LOG2, SOC_DRAM_LOG2};

    // Used by soc_interface and every SoC bench component as one event inside the chip.
    class soc_item extends uvm_sequence_item;

        `uvm_object_utils(soc_item)

        // Constructs the item.
        function new (string name = "soc_item");
            super.new(name);
        endfunction:new

        soc_event_t  Event;
        logic [31:0] Value;
        realtime     Stamp;

        soc_access_t Access;
        logic [63:0] Pc;
        logic [63:0] Addr;
        logic [3:0]  Size;
        priv_mode_t  Priv;
        priv_mode_t  DataMode;
        logic        Trap;
        logic        Interrupt;
        logic        ToS;
        logic [4:0]  Cause;
        logic        Sum;
        logic        Mxr;
        logic        Mprv;
        logic        Tvm;
        logic        Tsr;
        logic        Tw;

        // Returns the region of the memory map that holds a physical address.
        static function soc_region_t region (logic [63:0] a);
            foreach(REGION_BASE[i])
                if((a >> REGION_LOG2[i]) == (REGION_BASE[i] >> REGION_LOG2[i]))
                    return soc_region_t'(i);
            return (a >= SOC_IO_BASE && a < SOC_IO_LIMIT) ? R_IO_HOLE : R_OUTSIDE;
        endfunction:region

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return $sformatf("%s Value=%0h %s Pc=%0h Addr=%0h Size=%0d Priv=%0d Trap=%0d Interrupt=%0d ToS=%0d Cause=%0d at %0t",
                             Event.name(), Value, Access.name(), Pc, Addr, Size, Priv, Trap, Interrupt, ToS, Cause, Stamp);
        endfunction:convert2str

        // Compares the kind and the value of two events.
        virtual function bit do_compare (uvm_object rhs, uvm_comparer comparer);
            soc_item e;
            if(!$cast(e, rhs))
                `uvm_fatal(get_type_name(), "rhs is not a soc_item")
            return super.do_compare(rhs, comparer) && (Event == e.Event) && (Value === e.Value);
        endfunction:do_compare

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            soc_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not a soc_item")
            Event = r.Event;
            Value = r.Value;
            Stamp = r.Stamp;
            Access = r.Access;
            Pc = r.Pc;
            Addr = r.Addr;
            Size = r.Size;
            Priv = r.Priv;
            DataMode = r.DataMode;
            Trap = r.Trap;
            Interrupt = r.Interrupt;
            ToS = r.ToS;
            Cause = r.Cause;
            Sum = r.Sum;
            Mxr = r.Mxr;
            Mprv = r.Mprv;
            Tvm = r.Tvm;
            Tsr = r.Tsr;
            Tw = r.Tw;
        endfunction:do_copy

    endclass:soc_item

endpackage:soc_item_pkg

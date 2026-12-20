// Used by uart_ral_pkg and clint_env_pkg.
package apb_reg_adapter_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Used by uart_ral_pkg and clint_env_pkg as the frontdoor adapter.
    class apb_reg_adapter #(type T = uvm_sequence_item) extends uvm_reg_adapter;

        `uvm_object_param_utils(apb_reg_adapter #(T))

        // Creates the adapter with its name.
        function new (string name = "apb_reg_adapter");
            super.new(name);
            supports_byte_enable = 1;
            provides_responses   = 0;
        endfunction:new

        // Converts a register read or write into an APB transfer item.
        virtual function uvm_sequence_item reg2bus (const ref uvm_reg_bus_op rw);
            T item;
            item = T::type_id::create("item");
            item.rst    = 1'b1;
            item.PAddr  = rw.addr;
            item.PWrite = (rw.kind == UVM_WRITE);
            item.PWData = rw.data;
            item.PStrb  = (rw.kind == UVM_WRITE) ? rw.byte_en : '0;
            return item;
        endfunction:reg2bus

        // Converts an APB transfer item back into the register bus operation.
        virtual function void bus2reg (uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
            T item;
            if (!$cast(item, bus_item))
            begin
                `uvm_fatal(get_type_name(), "bus item is not the unit's APB item")
            end
            rw.kind    = item.PWrite ? UVM_WRITE : UVM_READ;
            rw.addr    = item.PAddr;
            rw.data    = item.PWrite ? item.PWData : item.PRData;
            rw.byte_en = item.PStrb;
            rw.status  = item.PSlvErr ? UVM_NOT_OK : UVM_IS_OK;
        endfunction:bus2reg

    endclass:apb_reg_adapter

endpackage:apb_reg_adapter_pkg

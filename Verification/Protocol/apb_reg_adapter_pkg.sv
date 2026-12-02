// =============================================================================
// apb_reg_adapter_pkg.sv
// -----------------------------------------------------------------------------
// Frontdoor RAL adapter for the APB peripheral envs (CLINT, PLIC, UART): turns
// a uvm_reg_bus_op into one APB transfer item of the unit env and back
// (AMBA APB IHI 0024: one 32-bit transfer, PSTRB byte strobes, PSLVERR).
//
// T is the unit's item class. It must have the fields rst, PAddr, PWrite,
// PWData, PStrb (inputs) and PRData, PSlvErr (outputs); every other field keeps
// its default. rst is set to 1 (reset released) so a register access never
// resets the DUT.
//
// Usage (in the unit env):
//   apb_reg_adapter #(<unit>_item) adapter = apb_reg_adapter #(<unit>_item)::type_id::create("adapter");
//   reg_model.default_map.set_sequencer(agent.seq, adapter);
// =============================================================================
package apb_reg_adapter_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // =========================================================================
    // apb_reg_adapter: uvm_reg_bus_op <-> one APB transfer item
    // =========================================================================
    class apb_reg_adapter #(type T = uvm_sequence_item) extends uvm_reg_adapter;

        `uvm_object_param_utils(apb_reg_adapter #(T))

        function new (string name = "apb_reg_adapter");
            super.new(name);
            supports_byte_enable = 1;
            provides_responses   = 0;
        endfunction:new

        virtual function uvm_sequence_item reg2bus (const ref uvm_reg_bus_op rw);
            T item;
            item = T::type_id::create("item");
            item.rst    = 1'b1;
            item.PAddr  = rw.addr;
            item.PWrite = (rw.kind == UVM_WRITE);
            item.PWData = rw.data;
            item.PStrb  = (rw.kind == UVM_WRITE) ? rw.byte_en : '0;   // PSTRB is low for reads (APB4)
            return item;
        endfunction:reg2bus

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

// Used by periph_env_pkg, clint_reg_block_pkg and plic_reg_block_pkg.
package apb_reg_adapter_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_item_pkg::*;

    // Used by periph_env as the frontdoor adapter of a register model on the APB agent.
    class apb_reg_adapter extends uvm_reg_adapter;

        `uvm_object_utils(apb_reg_adapter)

        // Creates the adapter with its name.
        function new (string name = "apb_reg_adapter");
            super.new(name);
            supports_byte_enable = 1;
            provides_responses   = 0;
        endfunction:new

        // Converts a register read or write into an APB transfer on the byte lanes of its address.
        virtual function uvm_sequence_item reg2bus (const ref uvm_reg_bus_op rw);
            apb_item item;
            bit [3:0] bytes;
            item = apb_item::type_id::create("item");
            bytes = (1 << ((rw.n_bits + 7) / 8)) - 1;
            item.PAddr  = rw.addr;
            item.PWrite = (rw.kind == UVM_WRITE);
            item.PWData = rw.data << (8 * rw.addr[1:0]);
            item.PStrb  = item.PWrite ? (bytes & rw.byte_en[3:0]) << rw.addr[1:0] : '0;
            return item;
        endfunction:reg2bus

        // Converts an APB transfer item back into the register bus operation.
        virtual function void bus2reg (uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
            apb_item item;
            if (!$cast(item, bus_item))
                `uvm_fatal(get_type_name(), "bus item is not an apb_item")
            rw.kind    = item.PWrite ? UVM_WRITE : UVM_READ;
            rw.addr    = item.PAddr;
            rw.data    = (item.PWrite ? item.PWData : item.PRData) >> (8 * item.PAddr[1:0]);
            rw.byte_en = item.PStrb >> item.PAddr[1:0];
            rw.status  = item.PSlvErr ? UVM_NOT_OK : UVM_IS_OK;
        endfunction:bus2reg

    endclass:apb_reg_adapter

    // Used by clint_reg_block_pkg and plic_reg_block_pkg as the base class of a 32-bit register.
    class apb_reg extends uvm_reg;

        `uvm_object_utils(apb_reg)

        logic [31:0] offset = '0;

        // Creates the register with its name, a 32-bit width and no coverage.
        function new (string name = "apb_reg");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction:new

        // Replaces a backdoor deposit by a bus write, so that the reference model of the bench sees the change.
        virtual task backdoor_write (uvm_reg_item rw);
            apb_item    it = apb_item::type_id::create("it");
            uvm_reg_map map = get_default_map();
            it.PWrite = 1'b1;
            it.PAddr = offset;
            it.PWData = 32'(rw.value[0]);
            it.PStrb = 4'hF;
            it.Gap = 1;
            rw.parent.start_item(it, -1, map.get_sequencer());
            rw.parent.finish_item(it);
            rw.status = UVM_IS_OK;
        endtask:backdoor_write

    endclass:apb_reg

endpackage:apb_reg_adapter_pkg

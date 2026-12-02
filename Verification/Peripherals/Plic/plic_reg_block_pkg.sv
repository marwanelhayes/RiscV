// =============================================================================
// plic_reg_block_pkg.sv
// -----------------------------------------------------------------------------
// UVM RAL model of the PLIC register map (offsets from the device base, block
// card B7 W3b). Accessed frontdoor through apb_reg_adapter_pkg; the stored
// registers also carry a backdoor path into the DUT for uvm_reg_access_seq.
//
// Registers (32 bits, every bit outside the named field is a read-only 0 field):
//   priority[id]  0x000004 + 4*(id-1)             field prio   [PRIO_W-1:0] RW
//   pending       0x001000                        field bits   [31:1]       RO, volatile
//   enable[c]     0x002000 + 0x80*c               field bits   [31:1]       RW
//   threshold[c]  0x200000 + 0x1000*c             field value  [PRIO_W-1:0] RW
//   claim[c]      0x200004 + 0x1000*c             field id     [31:0]       RW, volatile
//
// Excluded from the RAL built-in sequences BY THE CARD (Documentation/Notes/
// blocks/B7.md, W3 "Unit envs": registers that are volatile by spec are excluded
// from bit-bash and reset compare: PLIC pending and claim): pending (set by
// the gateways) and claim/complete (a read has a side effect, a write is not a
// stored value). They are also left out of uvm_reg_access_seq: that sequence
// needs a backdoor path and claim/complete has no storage. Their frontdoor
// behaviour is checked every cycle by the scoreboard.
// =============================================================================
package plic_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_reg: one 32-bit register with one named field and a backdoor slice
    // =========================================================================
    class plic_reg extends uvm_reg;

        `uvm_object_utils(plic_reg)

        bit [PLIC_OFF_W-1:0] offset = '0;

        function new (string name = "plic_reg");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction:new

        // uvm_reg_access_seq writes through the backdoor; a deposit into the flops is a state change
        // with no APB write, which the pin-level predictor and SVA cannot follow. The backdoor write
        // is an APB write issued directly on the interface instead (same as the CLINT env).
        virtual task backdoor_write (uvm_reg_item rw);
            virtual plic_interface vif;
            plic_item it = plic_item::type_id::create("bd_item");
            if (!uvm_config_db #(virtual plic_interface)::get(null, "", "INTF", vif))
                `uvm_fatal(get_type_name(), "INTF not set by the top")
            it.rst = 1'b1;
            it.Kind = K_PRIORITY;
            it.PWrite = 1'b1;
            it.PAddr = offset;
            it.PWData = 32'(rw.value[0]);
            it.PStrb = 4'hF;
            it.IrqSources = vif.IrqSources;
            vif.drv2intf(it);
            rw.status = UVM_IS_OK;
        endtask:backdoor_write

        // The named field, the backdoor signal (if any) and the read-only zero rest of the word
        function void add_named (string fname, int lsb, int size, string access, bit volatile_f, string hdl);
            uvm_reg_field f = uvm_reg_field::type_id::create(fname);
            f.configure(this, size, lsb, access, volatile_f, 0, 1, 0, 0);
            if (hdl != "")
                add_hdl_path_slice(hdl, lsb, size);
            if (lsb > 0)
            begin
                f = uvm_reg_field::type_id::create("rsvd_lo");
                f.configure(this, lsb, 0, "RO", 0, 0, 1, 0, 0);
            end
            if (lsb + size < 32)
            begin
                f = uvm_reg_field::type_id::create("rsvd_hi");
                f.configure(this, 32 - lsb - size, lsb + size, "RO", 0, 0, 1, 0, 0);
            end
        endfunction:add_named

    endclass:plic_reg

    // =========================================================================
    // plic_reg_block: the PLIC register map
    // =========================================================================
    class plic_reg_block extends uvm_reg_block;

        `uvm_object_utils(plic_reg_block)

        plic_reg prio [1:PLIC_SOURCES];
        plic_reg pending;
        plic_reg enable [2];
        plic_reg threshold [2];
        plic_reg claim [2];

        function new (string name = "plic_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction:new

        // Exclusions from the built-in sequences (see the header)
        function void exclude (plic_reg r, bit access_too);
            uvm_resource_db #(bit)::set({"REG::", r.get_full_name()}, "NO_REG_HW_RESET_TEST", 1);
            uvm_resource_db #(bit)::set({"REG::", r.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1);
            if (access_too)
                uvm_resource_db #(bit)::set({"REG::", r.get_full_name()}, "NO_REG_ACCESS_TEST", 1);
        endfunction:exclude

        function plic_reg make (string name, bit [25:0] offset, string rights);
            plic_reg r = plic_reg::type_id::create(name);
            r.configure(this, null, "");
            r.offset = offset;
            default_map.add_reg(r, uvm_reg_addr_t'(offset), rights);
            return r;
        endfunction:make

        virtual function void build ();
            configure(null, "");
            default_map = create_map("default_map", 0, 4, UVM_LITTLE_ENDIAN, 1);
            for (int id = 1; id <= PLIC_SOURCES; id++)
            begin
                prio[id] = make($sformatf("priority%0d", id), 26'(4 * id), "RW");
                prio[id].add_named("prio", 0, PLIC_PRIO_W, "RW", 0, $sformatf("Prio[%0d]", id));
            end
            pending = make("pending", 26'h001000, "RO");
            pending.add_named("bits", 1, PLIC_SOURCES, "RO", 1, "Pending");
            exclude(pending, 1);
            for (int c = 0; c < 2; c++)
            begin
                enable[c] = make($sformatf("enable%0d", c), 26'h002000 + 26'h80 * c, "RW");
                enable[c].add_named("bits", 1, PLIC_SOURCES, "RW", 0, $sformatf("Enable[%0d]", c));
                threshold[c] = make($sformatf("threshold%0d", c), 26'h200000 + 26'h1000 * c, "RW");
                threshold[c].add_named("value", 0, PLIC_PRIO_W, "RW", 0, $sformatf("Threshold[%0d]", c));
                claim[c] = make($sformatf("claim%0d", c), 26'h200004 + 26'h1000 * c, "RW");
                claim[c].add_named("id", 0, 32, "RW", 1, "");
                exclude(claim[c], 1);
            end
            add_hdl_path("plic_top.DUT");
            lock_model();
        endfunction:build

    endclass:plic_reg_block

endpackage:plic_reg_block_pkg

// =============================================================================
// clint_reg_block_pkg.sv
// -----------------------------------------------------------------------------
// UVM RAL model of the CLINT registers (ACLINT MSWI + MTIMER, SiFive layout),
// accessed through the APB frontdoor (apb_reg_adapter_pkg) and, for the built-in
// access sequence, through the backdoor paths into the DUT.
//
//   msip        @0x0000  bit 0 RW (reset 0); bits 31:1 read 0 and are not modelled as a field
//   mtimecmp lo @0x4000  RW, reset all ones
//   mtimecmp hi @0x4004  RW, reset all ones
//   mtime lo    @0xBFF8  RW, volatile (counts every TIMEBASE_DIV clocks)
//   mtime hi    @0xBFFC  RW, volatile
//
// Volatile registers are excluded from uvm_reg_bit_bash_seq and from the
// uvm_reg_hw_reset_seq compare BY THE CARD (Documentation/Notes/blocks/B7.md, W3
// "Unit envs": "Registers that are volatile by spec are excluded from bit-bash and
// reset compare by this card: mtime (counts)"). The fields are declared volatile,
// so a mirror check does not compare them.
// =============================================================================
package clint_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clint_item_pkg::*;

    // =========================================================================
    // clint_reg: one 32-bit CLINT register with one field of FIELD_W bits
    // =========================================================================
    class clint_reg extends uvm_reg;

        `uvm_object_utils(clint_reg)

        rand uvm_reg_field value;

        int unsigned field_w = 32;
        bit [31:0]   reset_value = 32'h0;
        bit          volatile_f = 0;
        bit [15:0]   offset = '0;

        function new (string name = "clint_reg");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction:new

        // uvm_reg_access_seq writes through the backdoor; a deposit into the flops is a state change
        // with no APB write, which the pin-level predictor and SVA cannot follow (and UVM deposits a
        // slice into the whole 64-bit register). The backdoor write is an APB write issued directly
        // on the interface instead: same register effect, visible to the monitor.
        virtual task backdoor_write (uvm_reg_item rw);
            virtual clint_interface vif;
            clint_item it = clint_item::type_id::create("bd_item");
            if (!uvm_config_db #(virtual clint_interface)::get(null, "", "INTF", vif))
                `uvm_fatal(get_type_name(), "INTF not set by the top")
            it.rst = 1'b1;
            it.PWrite = 1'b1;
            it.PAddr = offset;
            it.PWData = 32'(rw.value[0]);
            it.PStrb = 4'hF;
            it.Gap = 1;
            vif.drv2intf(it);
            rw.status = UVM_IS_OK;
        endtask:backdoor_write

        virtual function void build ();
            value = uvm_reg_field::type_id::create("value");
            value.configure(this, field_w, 0, "RW", volatile_f, reset_value, 1, 1, 0);
        endfunction:build

    endclass:clint_reg

    // =========================================================================
    // clint_reg_block: the five registers at their offsets
    // =========================================================================
    class clint_reg_block extends uvm_reg_block;

        `uvm_object_utils(clint_reg_block)

        clint_reg msip, mtimecmp_lo, mtimecmp_hi, mtime_lo, mtime_hi;

        function new (string name = "clint_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction:new

        // One register: field geometry, hdl slice of the DUT register, offset in the map
        local function clint_reg make (string name, int unsigned field_w, bit [31:0] reset_value, bit volatile_f,
                                       string hdl, int unsigned hdl_lsb, bit [15:0] offset);
            clint_reg r = clint_reg::type_id::create(name);
            r.field_w = field_w;
            r.reset_value = reset_value;
            r.volatile_f = volatile_f;
            r.offset = offset;
            r.configure(this, null, "");
            r.build();
            r.add_hdl_path_slice(hdl, hdl_lsb, field_w);
            default_map.add_reg(r, offset, "RW");
            return r;
        endfunction:make

        virtual function void build ();
            default_map = create_map("default_map", 0, 4, UVM_LITTLE_ENDIAN);
            add_hdl_path("clint_top.DUT");
            msip        = make("msip",        1,  32'h0,        0, "MsipBit", 0,  16'h0000);
            mtimecmp_lo = make("mtimecmp_lo", 32, 32'hFFFF_FFFF, 0, "TimeCmp", 0,  16'h4000);
            mtimecmp_hi = make("mtimecmp_hi", 32, 32'hFFFF_FFFF, 0, "TimeCmp", 32, 16'h4004);
            mtime_lo    = make("mtime_lo",    32, 32'h0,        1, "TimeCnt", 0,  16'hBFF8);
            mtime_hi    = make("mtime_hi",    32, 32'h0,        1, "TimeCnt", 32, 16'hBFFC);
            // The card excludes the counting register from bit-bash and the reset compare
            uvm_resource_db #(bit)::set({"REG::", mtime_lo.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_hi.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_lo.get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_hi.get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
        endfunction:build

    endclass:clint_reg_block

endpackage:clint_reg_block_pkg

// Used by clint_env_pkg.
package clint_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_reg_adapter_pkg::*;

    // Used by clint_reg_block as its registers.
    class clint_reg extends apb_reg;

        `uvm_object_utils(clint_reg)

        rand uvm_reg_field value;

        int unsigned field_w = 32;
        bit [31:0]   reset_value = 32'h0;
        bit          volatile_f = 0;

        // Constructs the register.
        function new (string name = "clint_reg");
            super.new(name);
        endfunction:new

        // Builds the single value field of the register.
        virtual function void build ();
            value = uvm_reg_field::type_id::create("value");
            value.configure(this, field_w, 0, "RW", volatile_f, reset_value, 1, 1, 0);
        endfunction:build

    endclass:clint_reg

    // Used by clint_env as reg_model.
    class clint_reg_block extends uvm_reg_block;

        `uvm_object_utils(clint_reg_block)

        clint_reg msip, mtimecmp_lo, mtimecmp_hi, mtime_lo, mtime_hi;

        // Constructs the register block.
        function new (string name = "clint_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction:new

        // Creates one register with its field geometry, DUT hdl slice and map offset.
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

        // Builds the map, the hdl root and the five CLINT registers and excludes mtime from bit-bash and reset tests.
        virtual function void build ();
            default_map = create_map("default_map", 0, 4, UVM_LITTLE_ENDIAN);
            add_hdl_path("clint_top.DUT");
            msip        = make("msip",        1,  32'h0,        0, "MsipBit", 0,  16'h0000);
            mtimecmp_lo = make("mtimecmp_lo", 32, 32'hFFFF_FFFF, 0, "TimeCmp", 0,  16'h4000);
            mtimecmp_hi = make("mtimecmp_hi", 32, 32'hFFFF_FFFF, 0, "TimeCmp", 32, 16'h4004);
            mtime_lo    = make("mtime_lo",    32, 32'h0,        1, "TimeCnt", 0,  16'hBFF8);
            mtime_hi    = make("mtime_hi",    32, 32'h0,        1, "TimeCnt", 32, 16'hBFFC);
            uvm_resource_db #(bit)::set({"REG::", mtime_lo.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_hi.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_lo.get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
            uvm_resource_db #(bit)::set({"REG::", mtime_hi.get_full_name()}, "NO_REG_HW_RESET_TEST", 1, this);
        endfunction:build

    endclass:clint_reg_block

endpackage:clint_reg_block_pkg

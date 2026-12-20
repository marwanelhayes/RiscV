// Used by decode_reg_block_pkg.
package decode_gpr_reg_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Used by gpr_reg_file in decode_gpr_reg_pkg.
    class gpr_reg extends uvm_reg;
        `uvm_object_utils(gpr_reg)

        rand uvm_reg_field value;
        string access = "RW";

        // Constructs the gpr_reg object with its name.
        function new(string name = "gpr_reg");
            super.new(name, FINAL_DATA_WIDTH, UVM_NO_COVERAGE);
        endfunction

        // Creates and configures the value field as an XLEN-bit field with the given access.
        virtual function void build();
            value = uvm_reg_field::type_id::create("value");
            value.configure(this, FINAL_DATA_WIDTH, 0, access, 1, '0, 1, 1, 1);
        endfunction
    endclass

    // Used by decode_reg_block_pkg.
    class gpr_reg_file extends uvm_reg_file;
        `uvm_object_utils(gpr_reg_file)

        gpr_reg regs[32];

        // Constructs the gpr_reg_file object with its name.
        function new(string name = "gpr_reg_file");
            super.new(name);
        endfunction

        // Creates the GPR registers and maps them into the block default map at their offsets.
        virtual function void build(uvm_reg_block parent, uvm_reg_map map);
            configure(parent, null, "RF");
            foreach (regs[i]) begin
                regs[i] = gpr_reg::type_id::create($sformatf("gpr%0d", i));
                if(i == 0)
                    regs[i].access = "RO";
                regs[i].configure(parent, this, "");
                regs[i].build();
                regs[i].add_hdl_path_slice($sformatf("M1.mem[%0d]", i), 0, FINAL_DATA_WIDTH);
                map.add_reg(regs[i], i*(FINAL_DATA_WIDTH/8), (i == 0) ? "RO" : "RW");
            end
        endfunction
    endclass

endpackage:decode_gpr_reg_pkg

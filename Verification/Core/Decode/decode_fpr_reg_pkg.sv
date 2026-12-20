// Used by decode_reg_block_pkg.
package decode_fpr_reg_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Used by fpr_reg_file in decode_fpr_reg_pkg.
    class fpr_reg extends uvm_reg;
        `uvm_object_utils(fpr_reg)

        rand uvm_reg_field value;

        // Constructs the fpr_reg object with its name.
        function new(string name = "fpr_reg");
            super.new(name, FINAL_FLP_WIDTH, UVM_NO_COVERAGE);
        endfunction

        // Creates and configures the value field as a read-write FLEN-bit field.
        virtual function void build();
            value = uvm_reg_field::type_id::create("value");
            value.configure(this, FINAL_FLP_WIDTH, 0, "RW", 1, '0, 1, 1, 1);
        endfunction
    endclass

    // Used by decode_reg_block_pkg.
    class fpr_reg_file extends uvm_reg_file;
        `uvm_object_utils(fpr_reg_file)

        fpr_reg regs[32];

        // Constructs the fpr_reg_file object with its name.
        function new(string name = "fpr_reg_file");
            super.new(name);
        endfunction

        // Creates the FPR registers and maps them into the block at their offsets.
        virtual function void build(uvm_reg_block parent, uvm_reg_map map);
            configure(parent, null, "FPRF");
            foreach (regs[i]) begin
                regs[i] = fpr_reg::type_id::create($sformatf("fpr%0d", i));
                regs[i].configure(parent, this, "");
                regs[i].build();
                regs[i].add_hdl_path_slice($sformatf("mem[%0d]", i), 0, FINAL_FLP_WIDTH);
                map.add_reg(regs[i], 32*(FINAL_DATA_WIDTH/8) + i*(FINAL_FLP_WIDTH/8), "RW");
            end
        endfunction
    endclass

endpackage:decode_fpr_reg_pkg

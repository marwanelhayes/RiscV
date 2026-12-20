// Used by decode_env_pkg, decode_predictor_pkg and decode_reg_checker_pkg.
package decode_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import decode_gpr_reg_pkg::*;
    import decode_fpr_reg_pkg::*;

    // Used by decode_env_pkg, decode_predictor_pkg and decode_reg_checker_pkg.
    class decode_reg_block extends uvm_reg_block;
        `uvm_object_utils(decode_reg_block)

        gpr_reg_file gpr_rf;
        fpr_reg_file fpr_rf;

        // Constructs the decode_reg_block object with its name.
        function new(string name = "decode_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction

        // Builds the register block with its default map and the GPR register file.
        virtual function void build();
            configure(null);
            default_map = create_map("default_map", 0, 4, UVM_LITTLE_ENDIAN);

            gpr_rf = gpr_reg_file::type_id::create("gpr_rf");
            gpr_rf.build(this, default_map);

            fpr_rf = fpr_reg_file::type_id::create("fpr_rf");
            fpr_rf.build(this, default_map);

            add_hdl_path("decode_top.DUT");
        endfunction
    endclass

endpackage:decode_reg_block_pkg

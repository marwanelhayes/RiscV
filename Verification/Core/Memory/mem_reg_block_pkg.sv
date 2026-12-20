// Used by mem_env_pkg and mem_ral_checker_pkg.
package mem_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Instantiated in mem_env as reg_block.
    class mem_reg_block extends uvm_reg_block;
        `uvm_object_utils(mem_reg_block)

        localparam int DEPTH = 2**(FINAL_ADDR_WIDTH - $clog2(FINAL_DATA_WIDTH/8));
        uvm_mem data_memory;

        // Constructs the register block with the given name.
        function new(string name = "mem_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction

        // Creates the default map and data memory, and sets the HDL root path.
        virtual function void build();
            configure(null);
            default_map = create_map("default_map", 0, FINAL_DATA_WIDTH/8,
                                     UVM_LITTLE_ENDIAN);
            data_memory = new("data_memory", DEPTH, FINAL_DATA_WIDTH,
                              "RW", UVM_NO_COVERAGE);
            data_memory.configure(this, "mem");
            default_map.add_mem(data_memory, '0, "RW");
            add_hdl_path("mem_top.DataMem");
        endfunction
    endclass

endpackage:mem_reg_block_pkg

// Used by fetch_env_pkg.
package fetch_mem_checker_pkg;

    import uvm_pkg::*;

    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import fetch_reg_block_pkg::*;
    import fetch_code_pkg::*;

    // Used by fetch_env_pkg.
    class fetch_mem_checker extends uvm_component;
        `uvm_component_utils(fetch_mem_checker)

        fetch_reg_block         fetch_regs;
        virtual fetch_interface vif;

        // Constructs the fetch_mem_checker component with its name and parent.
        function new(string name = "fetch_mem_checker", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        // Fetches the register block and the interface from the config database.
        virtual function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(fetch_reg_block)::get(this, "", "REG_BLOCK", fetch_regs))
                `uvm_fatal(get_type_name(), "checker could not receive register block")
            if(!uvm_config_db #(virtual fetch_interface)::get(this, "", "INTF", vif))
                `uvm_fatal(get_type_name(), "checker could not receive interface")
        endfunction

        // The image holds one 32-bit instruction per line; a DATA_WIDTH ROM
        task check_image();
            localparam int PER_WORD = FINAL_DATA_WIDTH / INSTR_WIDTH;
            int fd;
            int failures;
            logic [INSTR_WIDTH-1:0] image [$];
            logic [INSTR_WIDTH-1:0] line;
            logic [FINAL_DATA_WIDTH-1:0] expected;
            uvm_reg_data_t actual;
            uvm_status_e status;
            @(posedge vif.clk);
            failures = 0;
            fd = $fopen(program_file("binary1.txt"), "r");
            if(fd == 0)
                `uvm_fatal(get_type_name(), $sformatf("cannot open %s", program_file("binary1.txt")))
            while($fscanf(fd, "%b", line) == 1)
                image.push_back(line);
            for(int i = 0; i < fetch_reg_block::DEPTH; i++) begin
                expected = '0;
                for(int k = 0; k < PER_WORD; k++) begin
                    line = '0;
                    if(PER_WORD*i + k < image.size())
                        line = image[PER_WORD*i + k];
                    expected[INSTR_WIDTH*k +: INSTR_WIDTH] = overlay(PER_WORD*i + k, line);
                end
                fetch_regs.instruction_memory.peek(status, i, actual);
                if((status != UVM_IS_OK) || (actual[FINAL_DATA_WIDTH-1:0] !== expected)) begin
                    failures++;
                    `uvm_error(get_type_name(), $sformatf(
                        "word %0d mismatch: ROM=0x%0h image=0x%0h",
                        i, actual[FINAL_DATA_WIDTH-1:0], expected))
                end
            end
            $fclose(fd);

            if(failures == 0)
                `uvm_info(get_type_name(), "instruction ROM matches source image", UVM_LOW)
        endtask
    endclass

endpackage:fetch_mem_checker_pkg

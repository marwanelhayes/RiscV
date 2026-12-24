// Used by mem_top.
package mem_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import mem_env_pkg::*;
    import mem_seq_pkg::*;
    import mem_config_pkg::*;
    import shared_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_top through run_test as the default test.
    class mem_test extends block_test #(mem_config, mem_env, mem_seq, virtual mem_interface);

        `uvm_component_utils(mem_test)

        // Constructs the memory test with the given name and parent.
        function new (string name = "mem_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        mem_seq_no_rst main_sequence_no_rst;
        mem_directed_seq directed_sequence;

        // Creates the no-reset main sequence and the directed sequence.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            main_sequence_no_rst = mem_seq_no_rst::type_id::create("main_sequence_no_rst",this);
            directed_sequence = mem_directed_seq::type_id::create("directed_sequence",this);
        endfunction:build_phase

        // Loads the initial memory image and writes the page tables before the main sequence.
        virtual task pre_main ();
            env.memory_checker.check_initial_image();
            write_page_tables();
        endtask:pre_main

        // Page tables for the translated accesses (mem_item: TgtLevel, CaseIdx; mem_top ITLB stand-in).
        task write_page_tables ();
            localparam int BEYOND_PPN = 1 << (FINAL_ADDR_WIDTH - 12);
            localparam int RAM_PPN    = int'(TABLE_PA >> 12) - 1;
            localparam int WORD_SHIFT = $clog2(PTE_BYTES);
            logic [9:0]  fl;
            uvm_status_e status;
            for (int lvl = 0; lvl < TABLE_LEVELS; lvl++)
            begin
                logic [63:0] ent [64];
                foreach (ent[i])
                    ent[i] = '0;
                fl = {2'b0, 2'($urandom), 1'($urandom_range(0, 1)), 3'($urandom), 2'b11};
                if (lvl == 0)
                begin
                    foreach (ent[i])
                        if (i < 32)
                            ent[i] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 2'b0, 2'($urandom), 1'($urandom_range(0, 1)), 4'($urandom), 1'b1};
                    ent[0]  = {10'b0, 44'($urandom_range(0, RAM_PPN)), 2'b0, 2'b11, 1'($urandom_range(0, 1)), 1'($urandom), 1'($urandom), 3'b111};
                    ent[21] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0C7};
                    ent[22] = {10'b0, 44'(BEYOND_PPN), 10'h0CF};
                    ent[23] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0C7};
                    ent[24] = '0;
                    ent[25] = {10'b0, 44'h3, 10'h0C5};
                    ent[26] = {10'b0, 44'h3, 10'h001};
                    if (FINAL_DATA_WIDTH == 64)
                    begin
                        ent[28] = {1'b1, 9'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};
                        ent[29] = {1'b0, 2'b01, 7'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};
                        ent[30] = {3'b0, 7'h01, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};
                    end
                end
                else
                begin
                    ent[0] = {10'b0, 44'(table_ppn(lvl - 1)), 10'h001};
                    ent[1] = {10'b0, 44'h0, fl};
                    ent[2] = {10'b0, 44'h1, 10'h0C3};
                    ent[3] = {10'b0, 44'(table_ppn(lvl - 1)), 10'h041};
                    ent[4] = {10'b0, {MMU_PPN_W{1'b1}}, 10'h001};
                    ent[5] = '0;
                    ent[6] = 64'h5;
                    ent[7] = {10'b0, 44'(64'd1 << (lvl * MMU_IDX_W)), fl};
                    if (FINAL_DATA_WIDTH == 64)
                    begin
                        ent[8]  = {1'b1, 9'b0, 44'h0, 10'h0CB};
                        ent[9]  = {1'b0, 2'b11, 7'b0, 44'h0, 10'h0CB};
                        ent[10] = {3'b0, 7'h40, 44'h0, 10'h0CB};
                    end
                end
                foreach (ent[i])
                    env.mem_regs.data_memory.poke(status, int'((TABLE_PA + 34'((TABLE_LEVELS - 1 - lvl) * 4096)) >> WORD_SHIFT) + i,
                                                   FINAL_DATA_WIDTH'(ent[i]));
            end
            env.predictor.resync_from_memory();
        endtask:write_page_tables

        // Runs the no-reset sequence and then the directed sequence after the main sequence.
        virtual task post_main ();
            main_sequence_no_rst.start(env.agent.seq);
            directed_sequence.vif = configuration.vif;
            directed_sequence.start(env.agent.seq);
        endtask:post_main

    endclass:mem_test

    // Used by mem_top through run_test when +UVM_TESTNAME selects it.
    class mem_berr_test extends mem_test;

        `uvm_component_utils(mem_berr_test)

        // Constructs the bus-error test with the given name and parent.
        function new (string name = "mem_berr_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Disables the I/O window and downgrades the expected write-back error reports to info.
        virtual function void start_of_simulation_phase (uvm_phase phase);
            super.start_of_simulation_phase(phase);
            mem_item::no_io_window = 1;
            uvm_root::get().set_report_severity_id_override(UVM_ERROR, "SVA_CACHE_BERR", UVM_INFO);
        endfunction:start_of_simulation_phase

        // Runs only the random sequence, because the directed I/O accesses do not expect random write errors.
        virtual task post_main ();
            main_sequence_no_rst.start(env.agent.seq);
        endtask:post_main

        // Checks that a write-back error was seen and reports the count.
        virtual function void report_phase (uvm_phase phase);
            int n = uvm_report_server::get_server().get_id_count("SVA_CACHE_BERR");
            super.report_phase(phase);
            if(n == 0)
                `uvm_error(get_type_name(), "no write-back error seen: run with +AXI_BRESP_ERR_PCT=<n> +MEM_FENCEI")
            else
                `uvm_info(get_type_name(), $sformatf("%0d failed write-backs completed", n), UVM_LOW)
        endfunction:report_phase

    endclass:mem_berr_test

endpackage:mem_test_pkg

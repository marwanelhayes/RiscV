// =============================================================================
// mem_test_pkg.sv
// -----------------------------------------------------------------------------
// Memory stage test: active mem_env driven by mem_seq.
//
// Configuration, environment, main sequence and objection handling come from
// tb_base_pkg::block_test.
//
// Before the main sequence the data memory is checked against its initial
// image and, on RV32, the Sv32 page tables are written; afterwards a long
// sequence without resets exercises the caches.
// =============================================================================
package mem_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import mem_env_pkg::*;
    import mem_seq_pkg::*;
    import mem_config_pkg::*;
    import shared_pkg::*;
    import mem_item_pkg::*;

    // =========================================================================
    // mem_test: stand-alone Memory stage test
    // =========================================================================
    class mem_test extends block_test #(mem_config, mem_env, mem_seq, virtual mem_interface);

        `uvm_component_utils(mem_test)

        function new (string name = "mem_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        mem_seq_no_rst main_sequence_no_rst;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            main_sequence_no_rst = mem_seq_no_rst::type_id::create("main_sequence_no_rst",this);
        endfunction:build_phase

        virtual task pre_main ();
            env.memory_checker.check_initial_image();
            if (FINAL_DATA_WIDTH == 32)
                write_page_tables();
        endtask:pre_main

        // Sv32 tables for the translated accesses (mem_item Vpn1, mem_top ITLB stand-in):
        // root[0-7] one case each, root[0] -> leaf table, whose entries 0-31 cover the
        // pages of VA 0-0x1FFFF. Stores never reach the tables (mem_item Mmu), and no
        // root entry points at a data page, so the tables never change.
        // PTE = {PPN, RSW, D, A, G, U, X, W, R, V}
        task write_page_tables ();
            localparam logic [21:0] L0_PPN = 22'((TABLE_PA >> 12) + 1);
            localparam logic [21:0] RAM_PPN = 22'((TABLE_PA >> 12) - 1);   // last data page
            logic [31:0] root [8];
            logic [31:0] leaf [32];
            uvm_status_e status;
            root[0] = {L0_PPN, 10'h001};                                    // pointer
            root[1] = {22'h0, 2'b0, 2'($urandom), 1'b0, 3'($urandom), 2'b11}; // megapage at PA 0, R = V = 1
            root[2] = {22'h1, 10'h0C3};                                     // misaligned megapage
            root[3] = {L0_PPN, 10'h041};                                    // pointer with A (reserved)
            root[4] = {22'h3FFFFF, 10'h001};                                // pointer beyond RAM: PTE access fault
            root[5] = 32'h0;                                                // V = 0
            root[6] = 32'h5;                                                // R = 0, W = 1
            root[7] = {22'h400, 2'b0, 2'($urandom), 1'b0, 3'($urandom), 2'b11};  // megapage beyond RAM
            foreach (leaf[i])
                leaf[i] = {22'($urandom_range(0, RAM_PPN)), 2'b0, 2'($urandom), 1'b0, 4'($urandom), 1'b1};
            leaf[0]  = {22'($urandom_range(0, RAM_PPN)), 2'b0, 2'b11, 1'b0, 1'($urandom), 1'($urandom), 3'b111};
            leaf[24] = 32'h0;                                               // V = 0
            leaf[25] = {22'h3, 10'h0C5};                                    // R = 0, W = 1
            leaf[26] = {22'h3, 10'h001};                                    // pointer at level 0
            leaf[27] = {22'(RAM_PPN + 3), 10'h0CF};                         // leaf beyond RAM (PPN 0x20)
            foreach (root[i])
                env.reg_block.data_memory.poke(status, int'(TABLE_PA >> 2) + i, root[i]);
            foreach (leaf[i])
                env.reg_block.data_memory.poke(status, int'(TABLE_PA >> 2) + 1024 + i, leaf[i]);
            env.predictor.resync_from_memory();
        endtask:write_page_tables

        virtual task post_main ();
            main_sequence_no_rst.start(env.agent.seq);
        endtask:post_main

    endclass:mem_test

    // =========================================================================
    // mem_berr_test: mem_test with failing write-backs. Run with
    // +AXI_BRESP_ERR_PCT=<n> +MEM_FENCEI so evictions and FENCE.I flushes get
    // SLVERR. The cache must complete them (no hang, loads still match memory);
    // the expected SVA_CACHE_BERR reports are demoted and must occur.
    // =========================================================================
    class mem_berr_test extends mem_test;

        `uvm_component_utils(mem_berr_test)

        function new (string name = "mem_berr_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        virtual function void start_of_simulation_phase (uvm_phase phase);
            super.start_of_simulation_phase(phase);
            uvm_root::get().set_report_severity_id_override(UVM_ERROR, "SVA_CACHE_BERR", UVM_INFO);
        endfunction:start_of_simulation_phase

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

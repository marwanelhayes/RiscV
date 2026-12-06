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
            write_page_tables();
        endtask:pre_main

        // Page tables for the translated accesses (mem_item: TgtLevel, CaseIdx; mem_top ITLB stand-in).
        // One table page per level (mem_item_pkg), the table of level 0 being the leaf table:
        //  - level >= 1: entry 0 points one level down, entries 1..CASES are one case each
        //    (1 leaf, 2 misaligned leaf, 3 pointer with A, 4 pointer beyond RAM: PTE access fault,
        //     5 V = 0, 6 R = 0 W = 1, 7 leaf beyond RAM, RV64: 8 N, 9 PBMT, 10 reserved bits set);
        //  - level 0: entries 0-31 cover the pages of VA 0-0x1FFFF (random leaves), 22 and 24-26 and RV64 28-30
        //    the same special cases. Entries 21 and 23 are supervisor read/write pages, so a misaligned access that
        //    starts there faults on its high part (page 22: leaf beyond RAM, page 24: V = 0).
        // Stores never reach the tables (mem_item Mmu), and no entry points at a data page that
        // holds one, so the tables never change.
        // PTE = {N, PBMT, reserved, PPN, RSW, D, A, G, U, X, W, R, V}
        task write_page_tables ();
            localparam int BEYOND_PPN = 1 << (FINAL_ADDR_WIDTH - 12);               // first page past RAM
            localparam int RAM_PPN    = int'(TABLE_PA >> 12) - 1;                   // last data page
            localparam int WORD_SHIFT = $clog2(PTE_BYTES);
            logic [9:0]  fl;
            uvm_status_e status;
            for (int lvl = 0; lvl < TABLE_LEVELS; lvl++)
            begin
                logic [63:0] ent [64];
                foreach (ent[i])
                    ent[i] = '0;
                fl = {2'b0, 2'($urandom), 1'($urandom_range(0, 1)), 3'($urandom), 2'b11};   // D, A, G random; R = V = 1
                if (lvl == 0)
                begin
                    foreach (ent[i])
                        if (i < 32)
                            ent[i] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 2'b0, 2'($urandom), 1'($urandom_range(0, 1)), 4'($urandom), 1'b1};
                    ent[0]  = {10'b0, 44'($urandom_range(0, RAM_PPN)), 2'b0, 2'b11, 1'($urandom_range(0, 1)), 1'($urandom), 1'($urandom), 3'b111};
                    ent[21] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0C7};    // S-mode R + W, A = D = 1
                    ent[22] = {10'b0, 44'(BEYOND_PPN), 10'h0CF};                    // leaf beyond RAM
                    ent[23] = {10'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0C7};    // S-mode R + W, A = D = 1
                    ent[24] = '0;                                                   // V = 0
                    ent[25] = {10'b0, 44'h3, 10'h0C5};                              // R = 0, W = 1
                    ent[26] = {10'b0, 44'h3, 10'h001};                              // pointer at level 0
                    if (FINAL_DATA_WIDTH == 64)
                    begin
                        ent[28] = {1'b1, 9'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};   // N set
                        ent[29] = {1'b0, 2'b01, 7'b0, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};   // PBMT = 1
                        ent[30] = {3'b0, 7'h01, 44'($urandom_range(0, RAM_PPN)), 10'h0CF};  // reserved bit 54 set
                    end
                end
                else
                begin
                    ent[0] = {10'b0, 44'(table_ppn(lvl - 1)), 10'h001};             // pointer
                    ent[1] = {10'b0, 44'h0, fl};                                    // leaf at PA 0, R = V = 1
                    ent[2] = {10'b0, 44'h1, 10'h0C3};                               // misaligned superpage
                    ent[3] = {10'b0, 44'(table_ppn(lvl - 1)), 10'h041};             // pointer with A (reserved)
                    ent[4] = {10'b0, {MMU_PPN_W{1'b1}}, 10'h001};                   // pointer beyond RAM
                    ent[5] = '0;                                                    // V = 0
                    ent[6] = 64'h5;                                                 // R = 0, W = 1
                    ent[7] = {10'b0, 44'(64'd1 << (lvl * MMU_IDX_W)), fl};          // aligned superpage beyond RAM
                    if (FINAL_DATA_WIDTH == 64)
                    begin
                        ent[8]  = {1'b1, 9'b0, 44'h0, 10'h0CB};                     // N set
                        ent[9]  = {1'b0, 2'b11, 7'b0, 44'h0, 10'h0CB};              // PBMT = 3
                        ent[10] = {3'b0, 7'h40, 44'h0, 10'h0CB};                    // reserved bit 60 set
                    end
                end
                foreach (ent[i])
                    env.reg_block.data_memory.poke(status, int'((TABLE_PA + 34'((TABLE_LEVELS - 1 - lvl) * 4096)) >> WORD_SHIFT) + i,
                                                   FINAL_DATA_WIDTH'(ent[i]));
            end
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
            // A BRESP error on an uncached store is a StoreAccessFault the flat predictor cannot
            // predict (stimulus restriction of this test only, no check is relaxed)
            mem_item::no_io_window = 1;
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

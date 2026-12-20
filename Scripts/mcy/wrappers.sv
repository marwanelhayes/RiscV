// =============================================================================
// wrappers.sv
// -----------------------------------------------------------------------------
// One synthesizable wrapper per testbench top (mw_<top>) that instantiates the
// same design modules with the same parameter expressions as the testbench
// top. Used to elaborate a module exactly as the simulation sees it; the
// wrappers are not part of the simulation.
// =============================================================================

// ─── Unit tops ────────────────────────────────────────────────────────────────
module mw_csr_top;
    import shared_pkg::*;
    csr_file #(.DATA_WIDTH(FINAL_DATA_WIDTH),
        .PMP_COUNT(PMP_ENTRIES), .PMPADDR_W(PMP_ADDR_W), .ASID_W(MMU_ASID_W), .PPN_W(MMU_PPN_W)) DUT ();
endmodule

module mw_mem_top;
    import shared_pkg::*;
    // mem_top builds its PMA map from BENCH_MAP plus an I/O window over the top
    // 4 KiB of RAM (mem_item_pkg: IO_PAGES = 1).
    localparam pma_map_t PMA_MAP = '{MemBase: BENCH_MAP.MemBase, MemLog2: BENCH_MAP.MemLog2,
                                     RomBase: BENCH_MAP.RomBase, RomLog2: BENCH_MAP.RomLog2,
                                     IoBase: (64'd1 << FINAL_ADDR_WIDTH) - 64'(1 * 4096),
                                     IoLimit: 64'd1 << FINAL_ADDR_WIDTH};
    memory_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
        .CACHE_WAY(CACHE_WAY),
        .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .CACHE_READ_ONLY(DCACHE_READ_ONLY),
        .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .PMA_MAP(PMA_MAP),
        .TLB_COUNT(TLB_ENTRIES),
        .PMP_COUNT(PMP_ENTRIES),
        .PMPADDR_W(PMP_ADDR_W),
        .ASID_W(MMU_ASID_W),
        .VPN_W(MMU_VPN_W),
        .VPN_IDX_W(MMU_IDX_W),
        .PPN_W(MMU_PPN_W),
        .PTE_OFF_W(MMU_PTE_OFF_W)) DUT ();
endmodule

module mw_execute_top;
    import shared_pkg::*;
    execute_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .STAGES(FINAL_FPU_STAGES),
        .PMP_COUNT(PMP_ENTRIES), .PMPADDR_W(PMP_ADDR_W), .ASID_W(MMU_ASID_W), .PPN_W(MMU_PPN_W), .VPN_W(MMU_VPN_W)) DUT ();
endmodule

module mw_fetch_top;
    import shared_pkg::*;
    fetch_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES),
        .CACHE_WAY(CACHE_WAY),
        .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .CACHE_READ_ONLY(ICACHE_READ_ONLY),
        .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .PMA_MAP(BENCH_MAP),
        .INSTR_W(INSTR_WIDTH),
        .TLB_COUNT(TLB_ENTRIES),
        .PMP_COUNT(PMP_ENTRIES),
        .PMPADDR_W(PMP_ADDR_W),
        .ASID_W(MMU_ASID_W),
        .VPN_W(MMU_VPN_W),
        .VPN_IDX_W(MMU_IDX_W),
        .PPN_W(MMU_PPN_W)) DUT ();
endmodule

module mw_decode_top;
    import shared_pkg::*;
    decode_stage #(.DATA_WIDTH(FINAL_DATA_WIDTH),
        .ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH), .FLP_WIDTH(FINAL_FLP_WIDTH),
        .REG_ADDR_W(REG_ADDR_WIDTH)) DUT ();
endmodule

module mw_flp_top;
    import shared_pkg::*;
    risc_fpu #(.PRECISION(FINAL_PRECISION), .STAGES(FINAL_FPU_STAGES), .DATA_WIDTH(FINAL_DATA_WIDTH)) DUT ();
endmodule

module mw_rvc_top;
    c_expander #(.DATA_WIDTH(`XLEN)) DUT ();
endmodule

module mw_hazard_top;
    hazard_unit DUT ();
endmodule

module mw_risc_top;
    import shared_pkg::*;
    riscv_processor #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(FINAL_ADDR_WIDTH),
        .ALU_SUB_CONTROL_WIDTH(FINAL_ALU_SUB_CONTROL_WIDTH), .STAGES(FINAL_FPU_STAGES),
        .CACHE_TOTAL_LINES(CACHE_TOTAL_LINES), .CACHE_WAY(CACHE_WAY), .CACHE_LINE_WORDS(CACHE_LINE_WORDS),
        .ICACHE_READ_ONLY(ICACHE_READ_ONLY), .DCACHE_READ_ONLY(DCACHE_READ_ONLY), .CACHE_AXI_SIZE(CACHE_AXI_SIZE),
        .PMA_MAP(BENCH_MAP), .RESET_VECTOR(BENCH_RESET_VECTOR)) DUT ();
endmodule

module mw_pmp_top;
    import shared_pkg::*;
    pmp #(.ENTRIES(PMP_ENTRIES), .ADDR_W(PMP_ADDR_W)) DUT ();
endmodule

module mw_tlb_top;
    import shared_pkg::*;
    tlb #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ENTRIES(TLB_ENTRIES),
        .VPN_W(MMU_VPN_W), .VPN_IDX_W(MMU_IDX_W), .PPN_W(MMU_PPN_W), .ASID_W(MMU_ASID_W)) DUT ();
endmodule

module mw_ptw_top;
    import shared_pkg::*;
    ptw #(.DATA_WIDTH(FINAL_DATA_WIDTH), .VPN_W(MMU_VPN_W), .VPN_IDX_W(MMU_IDX_W), .PPN_W(MMU_PPN_W),
        .ASID_W(MMU_ASID_W), .PTE_OFF_W(MMU_PTE_OFF_W)) DUT ();
endmodule

module mw_clint_top;
    clint DUT ();
endmodule

module mw_plic_top;
    import shared_pkg::*;
    plic #(.SOURCES(PLIC_SOURCES), .PRIO_W(PLIC_PRIO_W), .OFF_W(26)) DUT ();
endmodule

module mw_uart_top;
    import shared_pkg::*;
    uart_16550 #(.OFF_W(8), .RX_DEPTH(UART_RX_DEPTH)) DUT ();
endmodule

module mw_bus_top;
    import shared_pkg::*;
    axi_decoder #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .CLINT_BASE(64'(SOC_CLINT_BASE)), .CLINT_LOG2(SOC_CLINT_LOG2), .IO_BASE(SOC_IO_BASE), .IO_LIMIT(SOC_IO_LIMIT),
        .ROM_BASE(SOC_ROM_BASE), .ROM_LOG2(SOC_ROM_LOG2),
        .DRAM_BASE(SOC_DRAM_BASE), .DRAM_LOG2(SOC_DRAM_LOG2)) DUT ();
    boot_rom #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .ROM_LOG2(SOC_ROM_LOG2)) Rom ();
    axi_apb_bridge #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .OFF_W(SOC_PLIC_LOG2),
        .NDEV(3), .DEV_BASE({SOC_UART_BASE, SOC_PLIC_BASE, SOC_FINISHER_BASE}),
        .DEV_LOG2({8'(SOC_UART_LOG2), 8'(SOC_PLIC_LOG2), 8'(SOC_FINISHER_LOG2)})) Bridge ();
    axi_apb_bridge #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH), .AXI_SIZE(CACHE_AXI_SIZE),
        .OFF_W(SOC_CLINT_LOG2),
        .NDEV(1), .DEV_BASE(SOC_CLINT_BASE), .DEV_LOG2(8'(SOC_CLINT_LOG2))) ClintBridge ();
endmodule

// rcc_top: four DUTs, PCLK_DIV = 1, 2, 3, 8
module mw_rcc_top;
    rcc #(.PCLK_DIV(1)) Dut0 ();
    rcc #(.PCLK_DIV(2)) Dut1 ();
    rcc #(.PCLK_DIV(3)) Dut2 ();
    rcc #(.PCLK_DIV(8)) Dut3 ();
endmodule

// ─── SoC top (also the riscv_soc wrapper) ─────────────────────────────────────
module mw_soc_top;
    import shared_pkg::*;
    riscv_soc #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE), .PCLK_DIV(SOC_PCLK_DIV)) DUT ();
endmodule

module mw_riscv_soc;
    import shared_pkg::*;
    riscv_soc #(.DATA_WIDTH(FINAL_DATA_WIDTH), .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE), .PCLK_DIV(SOC_PCLK_DIV)) DUT ();
endmodule

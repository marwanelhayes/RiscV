// Used by the simulator as the top-level testbench.
module pmp_top;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import pmp_test_pkg::*;

    bit clk;
    // Generates the clock.
    always #(CLK_PERIOD/2) clk = !clk;

    pmp_interface intf (clk);

    logic [PMP_ADDR_W:0] PmpNapotMask [PMP_ENTRIES];
    // Computes the NAPOT granule mask of each PMP entry from its address.
    always_comb
    begin
        for (int i = 0; i < PMP_ENTRIES; i++)
        begin
            PmpNapotMask[i] = ~({1'b0, intf.PmpAddr[i]} ^ ({1'b0, intf.PmpAddr[i]} + 1'b1));
        end
    end
    pmp #(.ENTRIES(PMP_ENTRIES), .ADDR_W(PMP_ADDR_W)) DUT
    (
        .PAddr(intf.PAddr),
        .ExtraGrains(intf.ExtraGrains),
        .IsFetch(intf.IsFetch),
        .IsStore(intf.IsStore),
        .Mode(intf.Mode),
        .PmpCfg(intf.PmpCfg),
        .PmpAddr(intf.PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .Allow(intf.Allow)
    );

    bind pmp pmp_sva #(.ENTRIES(ENTRIES)) PmpSva (.*);
    assign intf.Winner = DUT.PmpSva.Winner;
    assign intf.Partial = DUT.PmpSva.Partial;
    assign intf.MidOutside = DUT.PmpSva.MidOutside;

    logic [PMP_PA_W-1:0] PmaAddr;
    logic [4:0]          VirtAttr, BenchAttr;
    pma #(.PA_W(PMP_PA_W), .MAP(VIRT_MAP)) VirtPma
    (
        .PAddr(PmaAddr),
        .Exists(VirtAttr[4]),
        .Cacheable(VirtAttr[3]),
        .Executable(VirtAttr[2]),
        .Writable(VirtAttr[1]),
        .AmoOk(VirtAttr[0])
    );
    pma #(.PA_W(PMP_PA_W), .MAP(BENCH_MAP)) BenchPma
    (
        .PAddr(PmaAddr),
        .Exists(BenchAttr[4]),
        .Cacheable(BenchAttr[3]),
        .Executable(BenchAttr[2]),
        .Writable(BenchAttr[1]),
        .AmoOk(BenchAttr[0])
    );

    // Drives one address into both PMA checkers and compares {exists, cacheable, executable, writable, AMO}.
    task automatic pma_case (logic [63:0] addr, logic [4:0] virt, logic [4:0] bench);
        PmaAddr = PMP_PA_W'(addr);
        #1;
        if (VirtAttr !== virt || BenchAttr !== bench)
            uvm_report_error("DIRECTED", $sformatf("PMA of %0h: virt %b want %b, bench %b want %b",
                                                   addr, VirtAttr, virt, BenchAttr, bench));
    endtask:pma_case

    // Checks the region boundaries of the platform and the flat bench memory maps.
    initial
    begin
        logic [63:0] top;
        logic [4:0]  none, rom, io, mem;
        top  = 64'd1 << FINAL_ADDR_WIDTH;
        none = 5'b00000;
        rom  = 5'b11100;
        io   = 5'b10010;
        mem  = 5'b11111;
        pma_case(SOC_ROM_BASE - 1, none, mem);
        pma_case(SOC_ROM_BASE, rom, mem);
        pma_case(SOC_ROM_BASE + (64'd1 << SOC_ROM_LOG2) - 1, rom, mem);
        pma_case(SOC_ROM_BASE + (64'd1 << SOC_ROM_LOG2), none, mem);
        pma_case(SOC_IO_BASE - 1, none, none);
        pma_case(SOC_IO_BASE, io, none);
        pma_case(SOC_IO_LIMIT - 1, io, none);
        pma_case(SOC_IO_LIMIT, none, none);
        pma_case(SOC_DRAM_BASE, mem, none);
        pma_case(SOC_DRAM_BASE + (64'd1 << SOC_DRAM_LOG2) - 1, mem, none);
        pma_case(SOC_DRAM_BASE + (64'd1 << SOC_DRAM_LOG2), none, none);
        pma_case(top - 1, none, mem);
        pma_case(top, none, none);
        `uvm_info("DIRECTED", "DIRECTED pma_map_edges", UVM_LOW)
    end

    // Starts the PMP test.
    initial
    begin
        uvm_config_db #(virtual pmp_interface)::set(null, "", "INTF", intf);
        run_test("pmp_test");
    end

endmodule

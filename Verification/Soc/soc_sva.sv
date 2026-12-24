import uvm_pkg::*;
import shared_pkg::*;
import soc_item_pkg::*;

// Instantiated in riscv_soc as SocSva, bound by soc_top.
module soc_sva
(
    input logic                      clk,
    input logic                      ARst,
    input logic                      IMARValid,
    input logic [SOC_ADDR_WIDTH-1:0] IMARAddr,
    input logic                      CoreARValid,
    input logic [SOC_ADDR_WIDTH-1:0] CoreARAddr,
    input logic                      CoreAWValid,
    input logic [SOC_ADDR_WIDTH-1:0] CoreAWAddr,
    input logic                      UcReq,
    input logic                      AmoM,
    input logic [SOC_ADDR_WIDTH-1:0] UcAddr,
    input logic [1:0]                UcSize,
    input logic                      UcRead,
    input logic                      MTimerIrq,
    input logic                      RefillI,
    input logic                      EcallTrap,
    input logic                      DARValid,
    input logic                      DARReady,
    input logic [SOC_ADDR_WIDTH-1:0] DARAddr,
    input logic                      DAWValid,
    input logic                      DAWReady,
    input logic [SOC_ADDR_WIDTH-1:0] DAWAddr,
    input logic                      DRDone,
    input logic                      DBDone,
    input logic                      FaultM,
    input logic [4:0]                CauseM,
    input logic                      MExtIrqP,
    input logic                      SExtIrqP,
    input logic                      MExtIrq,
    input logic                      SExtIrq
);

    // Returns 1 when code may be fetched from the address.
    function automatic bit fetchable (logic [SOC_ADDR_WIDTH-1:0] a);
        return soc_item::region(64'(a)) inside {R_ROM, R_DRAM};
    endfunction:fetchable

    // Returns 1 when the address lies in the memory map.
    function automatic bit mapped (logic [SOC_ADDR_WIDTH-1:0] a);
        return soc_item::region(64'(a)) != R_OUTSIDE;
    endfunction:mapped

    // The instruction side never puts an address on the bus that may not be executed.
    a_fetch_region: assert property (@(posedge clk) disable iff (!ARst) IMARValid |-> fetchable(IMARAddr))
        else uvm_report_error("SOC_SVA", "fetch request to a region without execute right");
    // Covers an instruction access fault.
    a_fetch_region_cover: cover property (@(posedge clk) disable iff (!ARst) FaultM && CauseM == InstrAccessFault);

    // No read leaves the core for an address outside the map.
    a_read_mapped: assert property (@(posedge clk) disable iff (!ARst) CoreARValid |-> mapped(CoreARAddr))
        else uvm_report_error("SOC_SVA", "read request outside the memory map");
    // Covers a load access fault.
    a_read_mapped_cover: cover property (@(posedge clk) disable iff (!ARst) FaultM && CauseM == LoadAccessFault);

    // No write leaves the core for the ROM or for an address outside the map.
    a_write_mapped: assert property (@(posedge clk) disable iff (!ARst)
        CoreAWValid |-> mapped(CoreAWAddr) && soc_item::region(64'(CoreAWAddr)) != R_ROM)
        else uvm_report_error("SOC_SVA", "write request to the ROM or outside the memory map");
    // Covers a store access fault.
    a_write_mapped_cover: cover property (@(posedge clk) disable iff (!ARst) FaultM && CauseM == StoreAccessFault);

    // No atomic access starts on the uncached port.
    a_no_device_atomic: assert property (@(posedge clk) disable iff (!ARst) !(UcReq && AmoM))
        else uvm_report_error("SOC_SVA", "atomic access on the uncached port");
    // Covers an atomic access that faults.
    a_no_device_atomic_cover: cover property (@(posedge clk) disable iff (!ARst) FaultM && AmoM);

    // An access on the uncached port is naturally aligned, so a misaligned device access never reaches a device.
    a_io_aligned: assert property (@(posedge clk) disable iff (!ARst)
        UcReq |-> (UcAddr & ((3'd1 << UcSize) - 3'd1)) == 3'd0)
        else uvm_report_error("SOC_SVA", "misaligned access on the uncached port");
    // Covers an access on the uncached port.
    a_io_aligned_cover: cover property (@(posedge clk) disable iff (!ARst) UcReq);

    // Covers a timer interrupt that rises while a UART read is outstanding.
    c_irq_in_uart_read: cover property (@(posedge clk) disable iff (!ARst)
        UcRead && soc_item::region(64'(UcAddr)) == R_UART && $rose(MTimerIrq));
    // Covers a timer interrupt that rises while a PLIC read is outstanding.
    c_irq_in_plic_read: cover property (@(posedge clk) disable iff (!ARst)
        UcRead && soc_item::region(64'(UcAddr)) == R_PLIC && $rose(MTimerIrq));
    // Covers an instruction-side walk that fills the ITLB shortly before an ECALL trap.
    c_walk_before_ecall: cover property (@(posedge clk) disable iff (!ARst) RefillI ##[1:32] EcallTrap);

    logic DBusy;
    logic DLastDevice;

    // Returns 1 when the address belongs to a device.
    function automatic bit device (logic [SOC_ADDR_WIDTH-1:0] a);
        return soc_item::region(64'(a)) inside {R_FINISHER, R_CLINT, R_PLIC, R_UART};
    endfunction:device

    // Tracks the outstanding data-side bus transaction and whether the last one issued went to a device.
    always @(posedge clk or negedge ARst)
    begin
        if (!ARst)
        begin
            DBusy <= 1'b0;
            DLastDevice <= 1'b0;
        end
        else if ((DARValid && DARReady) || (DAWValid && DAWReady))
        begin
            DBusy <= 1'b1;
            if (DARValid)
                DLastDevice <= device(DARAddr);
            else
                DLastDevice <= device(DAWAddr);
        end
        else if (DRDone || DBDone)
        begin
            DBusy <= 1'b0;
        end
    end

    // A data access is issued only after the earlier one completed, so the bus order is the program order.
    a_data_order: assert property (@(posedge clk) disable iff (!ARst)
        (DARValid || DAWValid) |-> !DBusy && !(DARValid && DAWValid))
        else uvm_report_error("SOC_SVA", "data access issued while an earlier one is outstanding");
    // Covers an issued data access.
    a_data_order_cover: cover property (@(posedge clk) disable iff (!ARst) (DARValid && DARReady) || (DAWValid && DAWReady));
    // Covers a device access issued after a memory access.
    c_device_after_memory: cover property (@(posedge clk) disable iff (!ARst)
        !DLastDevice && ((DARValid && device(DARAddr)) || (DAWValid && device(DAWAddr))));
    // Covers a memory access issued after a device access.
    c_memory_after_device: cover property (@(posedge clk) disable iff (!ARst)
        DLastDevice && ((DARValid && !device(DARAddr)) || (DAWValid && !device(DAWAddr))));

    // The machine external line reaches the core two clock edges after the PLIC output.
    a_mext_sync: assert property (@(posedge clk) disable iff (!ARst) ##2 MExtIrq == $past(MExtIrqP, 2))
        else uvm_report_error("SOC_SVA", "machine external line not two edges after the PLIC");
    // Covers a rise of the machine external line at the core.
    a_mext_sync_cover: cover property (@(posedge clk) disable iff (!ARst) $rose(MExtIrq));

    // The supervisor external line reaches the core two clock edges after the PLIC output.
    a_sext_sync: assert property (@(posedge clk) disable iff (!ARst) ##2 SExtIrq == $past(SExtIrqP, 2))
        else uvm_report_error("SOC_SVA", "supervisor external line not two edges after the PLIC");
    // Covers a rise of the supervisor external line at the core.
    a_sext_sync_cover: cover property (@(posedge clk) disable iff (!ARst) $rose(SExtIrq));

endmodule

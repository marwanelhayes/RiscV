// =============================================================================
// ptw_sva.sv
// -----------------------------------------------------------------------------
// PTW assertions, bound by module type (ptw_top):
//   bind ptw ptw_sva PtwSva (.*);
// =============================================================================
import uvm_pkg::*;

module ptw_sva (
    input logic clk, rst,
    input logic ReqI, ReqD, PtwReadEn, PtwAddrFault, PtwReadDone,
    input logic RefillI, RefillD, FaultI, FaultAccI, FaultD, FaultAccD,
    input logic FaultClearI, FaultClearD, PTWBusy
);
    // A read in flight keeps the walker busy until its data arrives
    a_busy_until_done: assert property (@(posedge clk) disable iff (!rst) (PtwReadEn && !PtwReadDone) |=> PTWBusy)
        else uvm_report_error("SVA_PTW", "walker idle before the PTE read returned");

    a_one_refill: assert property (@(posedge clk) disable iff (!rst) !(RefillI && RefillD))
        else uvm_report_error("SVA_PTW", "both TLBs refilled in one cycle");

    a_refill_pulse: assert property (@(posedge clk) disable iff (!rst) (RefillI || RefillD) |=> !(RefillI || RefillD))
        else uvm_report_error("SVA_PTW", "refill lasted more than one cycle");

    a_no_read_on_fault: assert property (@(posedge clk) disable iff (!rst) PtwAddrFault |-> !PtwReadEn)
        else uvm_report_error("SVA_PTW", "PTE read issued to a faulting address");

    a_fault_held_i: assert property (@(posedge clk) disable iff (!rst) (FaultI && !FaultClearI) |=> FaultI)
        else uvm_report_error("SVA_PTW", "instruction walk fault dropped before it was cleared");

    a_fault_held_d: assert property (@(posedge clk) disable iff (!rst) (FaultD && !FaultClearD) |=> FaultD)
        else uvm_report_error("SVA_PTW", "data walk fault dropped before it was cleared");

    a_acc_with_fault: assert property (@(posedge clk) disable iff (!rst) (FaultAccI -> FaultI) && (FaultAccD -> FaultD))
        else uvm_report_error("SVA_PTW", "access-fault flag without a fault");

    a_known: assert property (@(posedge clk) disable iff (!rst) !$isunknown({PtwReadEn, RefillI, RefillD, FaultI, FaultAccI, FaultD, FaultAccD, PTWBusy}))
        else uvm_report_error("SVA_PTW", "unknown value on a PTW output");
endmodule

import uvm_pkg::*;
import shared_pkg::*;

// Used by ptw_top and risc_top via bind.
module ptw_sva (
    input logic clk, rst,
    input logic ReqI, ReqD, PtwReadEn, PtwAddrFault, PtwReadDone,
    input logic RefillI, RefillD, FaultI, FaultAccI, FaultD, FaultAccD,
    input logic FaultClearI, FaultClearD, PTWBusy,
    input logic Descend,
    input logic [2:0] Level,
    input logic [MMU_ASID_W-1:0] SatpAsid, RefillAsid
);
    logic ReadEn_q;
    logic [MMU_ASID_W-1:0] SatpAsid_q, WalkAsidReg, WalkAsid;

    // Registers the walker outputs for the next-cycle checks.
    always_ff @(posedge clk)
    begin
        ReadEn_q   <= PtwReadEn;
        SatpAsid_q <= SatpAsid;
        WalkAsidReg <= WalkAsid;
    end

    assign WalkAsid = (PtwReadEn && !ReadEn_q) ? SatpAsid_q : WalkAsidReg;

    // The walker stays busy until the PTE read returns.
    a_busy_until_done: assert property (@(posedge clk) disable iff (!rst) (PtwReadEn && !PtwReadDone) |=> PTWBusy)
        else uvm_report_error("SVA_PTW", "walker idle before the PTE read returned");
    // Cover: the walker waits for a PTE read.
    a_busy_until_done_cover: cover property (@(posedge clk) disable iff (!rst) (PtwReadEn && !PtwReadDone) ##1 PTWBusy);

    // The last PTE read of a walk gives a refill at once or a fault in the next cycle.
    a_walk_answer: assert property (@(posedge clk) disable iff (!rst) (PtwReadEn && PtwReadDone && !Descend) |-> (RefillI || RefillD) or ##1 (FaultI || FaultD))
        else uvm_report_error("SVA_PTW", "walk ended with no refill and no fault");
    // Cover: a walk ends with a fault on its last PTE read.
    a_walk_answer_cover: cover property (@(posedge clk) disable iff (!rst) (PtwReadEn && PtwReadDone && !Descend && !RefillI && !RefillD) ##1 (FaultI || FaultD));

    // At most one TLB is refilled in a cycle.
    a_one_refill: assert property (@(posedge clk) disable iff (!rst) !(RefillI && RefillD))
        else uvm_report_error("SVA_PTW", "both TLBs refilled in one cycle");
    // Cover: one TLB is refilled.
    a_one_refill_cover: cover property (@(posedge clk) disable iff (!rst) RefillI ^ RefillD);

    // A refill pulse lasts one cycle.
    a_refill_pulse: assert property (@(posedge clk) disable iff (!rst) (RefillI || RefillD) |=> !(RefillI || RefillD))
        else uvm_report_error("SVA_PTW", "refill lasted more than one cycle");
    // Cover: a refill pulse ends after one cycle.
    a_refill_pulse_cover: cover property (@(posedge clk) disable iff (!rst) (RefillI || RefillD) ##1 !(RefillI || RefillD));

    // No PTE read is issued to a faulting address.
    a_no_read_on_fault: assert property (@(posedge clk) disable iff (!rst) PtwAddrFault |-> !PtwReadEn)
        else uvm_report_error("SVA_PTW", "PTE read issued to a faulting address");
    // Cover: a faulting address issues no read.
    a_no_read_on_fault_cover: cover property (@(posedge clk) disable iff (!rst) PtwAddrFault && !PtwReadEn && PTWBusy);

    // An instruction-walk fault stays set until it is cleared.
    a_fault_held_i: assert property (@(posedge clk) disable iff (!rst) (FaultI && !FaultClearI) |=> FaultI)
        else uvm_report_error("SVA_PTW", "instruction walk fault dropped before it was cleared");
    // Cover: an instruction-walk fault waits for its clear.
    a_fault_held_i_cover: cover property (@(posedge clk) disable iff (!rst) (FaultI && !FaultClearI) ##1 FaultI);

    // A data-walk fault stays set until it is cleared.
    a_fault_held_d: assert property (@(posedge clk) disable iff (!rst) (FaultD && !FaultClearD) |=> FaultD)
        else uvm_report_error("SVA_PTW", "data walk fault dropped before it was cleared");
    // Cover: a data-walk fault waits for its clear.
    a_fault_held_d_cover: cover property (@(posedge clk) disable iff (!rst) (FaultD && !FaultClearD) ##1 FaultD);

    // An access-fault flag requires the matching fault flag.
    a_acc_with_fault: assert property (@(posedge clk) disable iff (!rst) (FaultAccI -> FaultI) && (FaultAccD -> FaultD))
        else uvm_report_error("SVA_PTW", "access-fault flag without a fault");
    // Cover: an access fault is flagged with its fault.
    a_acc_with_fault_cover: cover property (@(posedge clk) disable iff (!rst) (FaultAccI && FaultI) || (FaultAccD && FaultD));

    // The walker outputs are never unknown while reset is released.
    a_known: assert property (@(posedge clk) disable iff (!rst) !$isunknown({PtwReadEn, RefillI, RefillD, FaultI, FaultAccI, FaultD, FaultAccD, PTWBusy}))
        else uvm_report_error("SVA_PTW", "unknown value on a PTW output");
    // Cover: the outputs are known during a walk.
    a_known_cover: cover property (@(posedge clk) disable iff (!rst) PtwReadEn && !$isunknown({RefillI, RefillD, FaultI, FaultD, PTWBusy}));

    // A pointer step lowers the walk level by one.
    a_level_down: assert property (@(posedge clk) disable iff (!rst) Descend |=> Level == $past(Level) - 3'd1)
        else uvm_report_error("SVA_PTW", "level did not drop by one after a pointer");
    // Cover: a pointer step lowers the walk level by one.
    a_level_down_cover: cover property (@(posedge clk) disable iff (!rst) Descend ##1 Level == $past(Level) - 3'd1);

    // A refill carries the ASID latched at walk start.
    a_refill_asid: assert property (@(posedge clk) disable iff (!rst) (RefillI || RefillD) |-> RefillAsid == WalkAsid)
        else uvm_report_error("SVA_PTW", "refill tagged with an ASID other than the one latched at walk start");
    // Cover: a refill carries the ASID latched at walk start.
    a_refill_asid_cover: cover property (@(posedge clk) disable iff (!rst) (RefillI || RefillD) && RefillAsid == WalkAsid && SatpAsid != WalkAsid);

    // Reset clears the read request, the refills and the faults.
    a_reset_idle: assert property (@(posedge clk) !rst |-> !(PtwReadEn || RefillI || RefillD || FaultI || FaultAccI || FaultD || FaultAccD))
        else uvm_report_error("SVA_PTW", "walker output active in reset");
    // Cover: reset falls while a PTE read waits.
    a_reset_idle_cover: cover property (@(posedge clk) (rst && PtwReadEn && !PtwReadDone) ##1 !rst);
    // Cover: a data request arrives during an instruction walk.
    c_data_in_instr_walk: cover property (@(posedge clk) disable iff (!rst) (PtwReadEn && ReqI && !ReqD) ##1 (PtwReadEn && ReqI && ReqD));
    // Cover: an instruction request arrives during a data walk.
    c_instr_in_data_walk: cover property (@(posedge clk) disable iff (!rst) (PtwReadEn && ReqD && !ReqI) ##1 (PtwReadEn && ReqD && ReqI));
endmodule

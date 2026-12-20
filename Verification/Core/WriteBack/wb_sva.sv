import uvm_pkg::*;
import shared_pkg::*;

// Used by risc_top and writeback_top via bind.
module wb_sva (
    input logic clk, rst,
    input logic StallF, PCSrcE, TrapIsSet,
    input logic [FINAL_DATA_WIDTH-1:0] PCF, PCPlus4F, PCBranchE, CsrOutPC
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // After a trap the PC must take the trap target.
    a_trap: assert property (TrapIsSet |=> PCF == $past(CsrOutPC))
        else uvm_report_error("SVA_WB", "PC did not take the trap/mret target");
    // Cover: a trap redirects the PC.
    a_trap_cover: cover property (TrapIsSet |=> PCF == $past(CsrOutPC));
    // A taken branch must redirect the PC to the branch target.
    a_branch: assert property (!TrapIsSet && PCSrcE |=> PCF == $past(PCBranchE))
        else uvm_report_error("SVA_WB", "PC did not take the branch target");
    // Cover: a taken branch redirects the PC.
    a_branch_cover: cover property (!TrapIsSet && PCSrcE |=> PCF == $past(PCBranchE));
    // The PC holds while fetch is stalled.
    a_stall: assert property (!TrapIsSet && !PCSrcE && StallF |=> $stable(PCF))
        else uvm_report_error("SVA_WB", "PC changed while StallF");
    // Cover: the PC holds during a stall.
    a_stall_cover: cover property (!TrapIsSet && !PCSrcE && StallF |=> $stable(PCF));
    // Without a redirect or a stall the PC advances by four.
    a_seq: assert property (!TrapIsSet && !PCSrcE && !StallF |=> PCF == $past(PCPlus4F))
        else uvm_report_error("SVA_WB", "PC did not advance to PC+4");
    // Cover: the PC advances by four.
    a_seq_cover: cover property (!TrapIsSet && !PCSrcE && !StallF |=> PCF == $past(PCPlus4F));
    // The PC is never unknown.
    a_known: assert property (!$isunknown(PCF))
        else uvm_report_error("SVA_WB", "X on PCF");
    // Cover: the PC is known.
    a_known_cover: cover property (!$isunknown(PCF));
endmodule

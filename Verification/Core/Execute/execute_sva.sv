import uvm_pkg::*;
import shared_pkg::*;

// Used by execute_stage via bind as ExecuteSva.
module execute_sva (
    input logic clk, rst,
    input logic StallE, StallM, FlushM,
    input logic ValidE, ValidM, PCSrcE, TrapIsSet,
    input gpr_t RdE, RdM,
    input logic RegWriteE, RegWriteM, MemWriteE, MemWriteM, MemReadE, MemReadM, FPURegWriteM,
    input logic [FINAL_DATA_WIDTH-1:0] ResultE, ALUOutM,

    input logic AmoE, AmoM, IllegaleInstructionE, FpLoadE, FpStoreE, FetchExcE,
    input amo_op_t AmoOpE, AmoOpM,
    input logic [2:0] funct3E,
    input logic [FINAL_DATA_WIDTH-1:0] AddressE, ExcTvalE,
    input logic ExcValidE, ExcValidM, CsrAccessM, MRetM, SRetM, WfiM,
    input exc_cause_t ExcCauseE,
    input logic FpuIssue, DivIssue,
    input pipe_pkg::idex_t IdExE,
    input logic FenceIStartE, SerializeM
);
    logic AmoMisalignedE;
    logic PlainMisalignedE, MisalignedFpDouble;
    logic [FINAL_DATA_WIDTH-1:0] AccessMaskE;
    // Derives the access mask and misalignment flags from AddressE and funct3E.
    always_comb
    begin
        AmoMisalignedE = (load_store_t'(funct3E) == D) ? (|AddressE[2:0]) : (|AddressE[1:0]);
        AccessMaskE = (FINAL_DATA_WIDTH'(1) << funct3E[1:0]) - 1'b1;
        MisalignedFpDouble = FINAL_DATA_WIDTH == 32 && (FpLoadE || FpStoreE) &&
                             load_store_t'(funct3E) == D && (|AddressE[1:0]);
        PlainMisalignedE = |(AddressE & AccessMaskE);
    end
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that a flush of EX/MEM produces a bubble with its control bits cleared.
    a_flush: assert property (FlushM |=> !ValidM && !RegWriteM && !MemWriteM && !MemReadM && !FPURegWriteM && !AmoM)
        else uvm_report_error("SVA_EXECUTE", "FlushM did not leave a bubble in EX/MEM");
    // Covers a flush of EX/MEM producing a bubble.
    a_flush_cover: cover property (FlushM |=> !ValidM && !RegWriteM && !MemWriteM && !MemReadM && !FPURegWriteM && !AmoM);
    // Checks that EX/MEM holds its values while StallM is asserted without a flush.
    a_stall: assert property (StallM && !FlushM |=> $stable({ValidM, RdM, RegWriteM, MemWriteM, MemReadM, ALUOutM, AmoM, AmoOpM}))
        else uvm_report_error("SVA_EXECUTE", "EX/MEM changed while StallM");
    // Covers a stall of EX/MEM holding its values.
    a_stall_cover: cover property (StallM && !FlushM |=> $stable({ValidM, RdM, RegWriteM, MemWriteM, MemReadM, ALUOutM, AmoM, AmoOpM}));
    // Checks that EX/MEM captures the executed values when neither stall nor flush is active.
    a_advance: assert property (!StallM && !FlushM |=> ValidM == $past(ValidE) && RdM == $past(RdE) &&
                                RegWriteM == $past(RegWriteE) && MemWriteM == $past(MemWriteE) && ALUOutM == $past(ResultE) &&
                                AmoM == $past(AmoE) && AmoOpM == $past(AmoOpE))
        else uvm_report_error("SVA_EXECUTE", "EX/MEM did not capture the EX result");
    // Covers EX/MEM capturing the executed values.
    a_advance_cover: cover property (!StallM && !FlushM |=> ValidM == $past(ValidE) && RdM == $past(RdE) &&
                                RegWriteM == $past(RegWriteE) && MemWriteM == $past(MemWriteE) && ALUOutM == $past(ResultE) &&
                                AmoM == $past(AmoE) && AmoOpM == $past(AmoOpE));
    // Checks that a PC redirect occurs only for a valid, unstalled EX instruction.
    a_redirect_commit: assert property (PCSrcE |-> ValidE && !StallE)
        else uvm_report_error("SVA_EXECUTE", "branch redirect raised while EX is stalled or empty");
    // Covers a PC redirect from EX.
    a_redirect_commit_cover: cover property (PCSrcE |-> ValidE && !StallE);
    // Checks that a trap is taken only for a valid, unstalled MEM instruction.
    a_trap_at_m: assert property (TrapIsSet |-> ValidM && !StallM)
        else uvm_report_error("SVA_EXECUTE", "trap or return raised while M is stalled or empty");
    // Covers a trap taken at MEM.
    a_trap_at_m_cover: cover property (TrapIsSet |-> ValidM && !StallM);
    // Checks that a flush of EX/MEM clears the exception, CSR, MRET, SRET and WFI controls.
    a_exc_flush: assert property (FlushM |=> !ExcValidM && !CsrAccessM && !MRetM && !SRetM && !WfiM)
        else uvm_report_error("SVA_EXECUTE", "FlushM retained exception or CSR controls");
    // Covers a flush of EX/MEM clearing the exception and system controls.
    a_exc_flush_cover: cover property (FlushM |=> !ExcValidM && !CsrAccessM && !MRetM && !SRetM && !WfiM);
    // Checks that FENCE.I starts exactly when a valid one leaves EX with no trap or serialize ahead of it.
    a_fencei: assert property (FenceIStartE == (ValidE && IdExE.FenceIE && !StallE && !TrapIsSet && !SerializeM))
        else uvm_report_error("SVA_EXECUTE", "FENCE.I start does not match the EX instruction");
    // Covers FENCE.I starting.
    a_fencei_cover: cover property (FenceIStartE);
    // Checks that a valid MEM instruction never issues to the FPU or divider.
    a_issue: assert property (ValidM |-> !FpuIssue && !DivIssue)
        else uvm_report_error("SVA_EXECUTE", "younger multi-cycle instruction issued before M cleared");
    // Covers a divide that issues in the cycle after M cleared.
    a_issue_cover: cover property (ValidM ##1 !ValidM && DivIssue);
    // Checks that the MEM control signals contain no X values.
    a_known: assert property (!$isunknown({ValidM, RegWriteM, MemWriteM, MemReadM, AmoM, PCSrcE, TrapIsSet}))
        else uvm_report_error("SVA_EXECUTE", "X on EX/MEM control or redirect");
    // Covers the MEM control signals being known.
    a_known_cover: cover property (!$isunknown({ValidM, RegWriteM, MemWriteM, MemReadM, AmoM, PCSrcE, TrapIsSet}));

    // Checks that EX leaves the misalignment of an LR, SC or AMO* to MEM, which knows whether the page is accessible.
    a_amo_no_trap: assert property (AmoE && !IllegaleInstructionE |-> !ExcValidE)
        else uvm_report_error("SVA_EXECUTE", "LR/SC/AMO* trapped in EX");
    // Covers a misaligned LR, SC or AMO* that EX passes on.
    a_amo_no_trap_cover: cover property (AmoE && !IllegaleInstructionE && AmoMisalignedE && !ExcValidE);
    // Covers an AMO misaligned load.
    c_amo_misaligned_load: cover property (ValidE && AmoE && !IllegaleInstructionE && AmoMisalignedE && !MemWriteE);
    // Covers an AMO misaligned store.
    c_amo_misaligned_store: cover property (ValidE && AmoE && !IllegaleInstructionE && AmoMisalignedE && MemWriteE);

    // RV32 double transfers spanning three words trap before MEM.
    a_fp_misaligned: assert property (ValidE && !FetchExcE && !IllegaleInstructionE && MisalignedFpDouble |->
        ExcValidE && ExcTvalE == AddressE && ExcCauseE == (FpStoreE ? StoreAddrMisaligned : LoadAddrMisaligned))
        else uvm_report_error("SVA_EXECUTE", "RV32 double trap cause or address wrong");
    // Covers a misaligned RV32 double FP transfer trapping in EX.
    c_fp_misaligned: cover property (ValidE && MisalignedFpDouble && ExcValidE);

    // All other plain accesses use the normal split path.
    a_plain_misaligned: assert property (ValidE && !AmoE && (MemReadE || MemWriteE) && PlainMisalignedE && !MisalignedFpDouble |->
                                        !(ExcValidE && (ExcCauseE inside {LoadAddrMisaligned, StoreAddrMisaligned})))
        else uvm_report_error("SVA_EXECUTE", "plain misaligned load/store raised a misalignment trap");
    // Covers a plain misaligned load without an exception.
    c_plain_misaligned_load: cover property (ValidE && !AmoE && MemReadE && PlainMisalignedE && !ExcValidE);
    // Covers a plain misaligned store without an exception.
    c_plain_misaligned_store: cover property (ValidE && !AmoE && MemWriteE && PlainMisalignedE && !ExcValidE);
endmodule

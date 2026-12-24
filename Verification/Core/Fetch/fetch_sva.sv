import uvm_pkg::*;
import shared_pkg::*;
import pipe_pkg::*;

// Used by fetch_stage via bind as FetchSva.
module fetch_sva (
    input logic clk, rst,
    input logic StallD, FlushD,
    input logic [FINAL_DATA_WIDTH-1:0] PCF, PCPlus4F,
    input logic [INSTR_WIDTH-1:0]      InstructionF,
    input logic FetchExcF,
    input ifid_t IfIdD,

    input logic CacheHitF, CacheHitRawF, CompressedF, HiFetchF, SplitF,
    input logic [FINAL_DATA_WIDTH-1:0] FetchVAddrF,
    input logic BufValidF,
    input logic [15:0] BufParcelF,
    input logic [FINAL_DATA_WIDTH-1:1] BufAddrF,

    input vm_mode_t SatpMode,
    input logic ITLBMissF, FetchPageF, TranslateF, ITLBHit, ITLBPageFault, ITLBVAFault,
    input logic RefillI, FaultI, FaultAccI,
    input logic [2:0] RefillLevel,
    input logic BusErrF, BusErrHeldF
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that PC+4 is taken for a 32-bit instruction.
    a_pc_plus4: assert property (!CompressedF |-> PCPlus4F == PCF + FINAL_DATA_WIDTH'(4))
        else uvm_report_error("SVA_FETCH", "PCPlus4F != PCF + 4 for a 32-bit instruction");
    // Covers a 32-bit instruction advancing the PC by four.
    a_pc_plus4_cover: cover property (!CompressedF && PCPlus4F == PCF + FINAL_DATA_WIDTH'(4));
    // Checks that PC+4 minus PC is two exactly when the instruction is compressed.
    a_compressed_step: assert property (1'b1 |-> (PCPlus4F - PCF == FINAL_DATA_WIDTH'(2)) == CompressedF)
        else uvm_report_error("SVA_FETCH", "PCPlus4F - PCF is 2 iff the instruction is compressed");
    // Covers a compressed instruction advancing the PC by two.
    a_compressed_step_cover: cover property (CompressedF && PCPlus4F - PCF == FINAL_DATA_WIDTH'(2));
    // Checks that a flush leaves a NOP bubble in IF/ID.
    a_flush: assert property (FlushD |=> !IfIdD.ValidD && IfIdD.InstructionD == 32'h13 && IfIdD.PCPlus4D == '0)
        else uvm_report_error("SVA_FETCH", "FlushD did not leave a NOP bubble in IF/ID");
    // Covers a flush producing a NOP bubble in IF/ID.
    a_flush_cover: cover property (FlushD |=> !IfIdD.ValidD && IfIdD.InstructionD == 32'h13 && IfIdD.PCPlus4D == '0);
    // Checks that IF/ID holds its values while StallD is asserted without a flush.
    a_stall: assert property (StallD && !FlushD |=> $stable(IfIdD.ValidD) && $stable(IfIdD.InstructionD) && $stable(IfIdD.PCPlus4D))
        else uvm_report_error("SVA_FETCH", "IF/ID changed while StallD");
    // Covers a stall holding the IF/ID values.
    a_stall_cover: cover property (StallD && !FlushD |=> $stable(IfIdD.ValidD) && $stable(IfIdD.InstructionD) && $stable(IfIdD.PCPlus4D));
    // Checks that IF/ID captures the fetched instruction when neither stall nor flush is active.
    a_advance: assert property (!StallD && !FlushD |=> IfIdD.ValidD && IfIdD.InstructionD == ($past(FetchExcF) ? 32'h13 : $past(InstructionF)) && IfIdD.PCPlus4D == $past(PCPlus4F) &&
                                        IfIdD.FetchExcD == $past(FetchExcF) &&
                                        (!IfIdD.FetchExcD || IfIdD.FetchExcCauseD == ($past(FetchPageF) ? InstrPageFault : InstrAccessFault)))
        else uvm_report_error("SVA_FETCH", "IF/ID did not capture the fetched instruction");
    // Covers IF/ID capturing the fetched instruction.
    a_advance_cover: cover property (!StallD && !FlushD |=> IfIdD.ValidD && IfIdD.InstructionD == ($past(FetchExcF) ? 32'h13 : $past(InstructionF)) && IfIdD.PCPlus4D == $past(PCPlus4F));
    // Checks that a refill bus error is held as a fetch access fault until fetch advances.
    a_bus_error_fault: assert property (BusErrF |-> FetchExcF && !FetchPageF ##1 ($past(!StallD || FlushD) || BusErrF))
        else uvm_report_error("SVA_FETCH", "refill bus error is not held as a fetch access fault");
    // Covers a refill bus error that a stall holds.
    a_bus_error_fault_cover: cover property (BusErrHeldF);
    // Covers a fetch fault propagating into IF/ID.
    c_fetch_exc: cover property (!StallD && !FlushD && FetchExcF |=> IfIdD.FetchExcD);
    // Checks that a flush clears any fetch fault in IF/ID.
    a_flush_no_exc: assert property (FlushD |=> !IfIdD.FetchExcD)
        else uvm_report_error("SVA_FETCH", "FlushD left a fetch fault in IF/ID");
    // Covers a flush that removes a fetch fault from IF/ID.
    a_flush_no_exc_cover: cover property (FlushD && IfIdD.FetchExcD ##1 !IfIdD.FetchExcD);
    // Checks that no I-cache read is issued during an ITLB miss.
    a_no_fetch_on_miss: assert property (ITLBMissF |-> !ICache.CPUReadEn)
        else uvm_report_error("SVA_FETCH", "I-cache request during an ITLB miss");
    // Covers an ITLB miss with no I-cache read.
    a_no_fetch_on_miss_cover: cover property (ITLBMissF && !ICache.CPUReadEn);
    // Covers an ITLB miss refilled at leaf level 0 and then hit.
    c_itlb_refill: cover property (ITLBMissF && RefillI && RefillLevel == 3'd0 ##1 ITLBHit);
    // Covers an ITLB miss refilled at a superpage level and then hit.
    c_itlb_refill_super: cover property (ITLBMissF && RefillI && RefillLevel != 3'd0 ##1 ITLBHit);
    // Checks that a non-canonical PC raises a page fault and never starts a page walk.
    a_vafault_no_walk: assert property (TranslateF && ITLBVAFault |-> !ITLBMissF)
        else uvm_report_error("SVA_FETCH", "walk requested for a non-canonical PC");
    // Covers a non-canonical PC translation with no page walk.
    a_vafault_no_walk_cover: cover property (TranslateF && ITLBVAFault && !ITLBMissF);
    // Checks that a non-canonical PC raises a fetch page fault.
    a_vafault_page: assert property (TranslateF && ITLBVAFault |-> FetchPageF && FetchExcF)
        else uvm_report_error("SVA_FETCH", "non-canonical PC is not a fetch page fault");
    // Covers a non-canonical PC raising a fetch page fault.
    a_vafault_page_cover: cover property (TranslateF && ITLBVAFault && FetchPageF && FetchExcF);
    // Checks that a virtual-address fault does not occur in Bare mode.
    a_vafault_mode: assert property (ITLBVAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_FETCH", "VAFault in Bare mode");
    // Covers a virtual-address fault with translation enabled.
    a_vafault_mode_cover: cover property (ITLBVAFault && SatpMode != Bare);
    // Covers an ITLB page fault becoming an instruction page fault in IF/ID.
    c_tlb_page_fault: cover property (!StallD && !FlushD && TranslateF && ITLBHit && ITLBPageFault ##1 IfIdD.FetchExcCauseD == InstrPageFault);
    // Covers a page-table walk fault becoming an instruction page fault in IF/ID.
    c_walk_page_fault: cover property (!StallD && !FlushD && FaultI && !FaultAccI ##1 IfIdD.FetchExcCauseD == InstrPageFault);
    // Covers a page-table walk access fault becoming an instruction access fault in IF/ID.
    c_walk_access_fault: cover property (!StallD && !FlushD && FaultI && FaultAccI ##1 IfIdD.FetchExcD && IfIdD.FetchExcCauseD == InstrAccessFault);
    // Checks that a straddle whose low half is buffered at PC completes in one access at PC + 2.
    a_buf_sequential_hit: assert property (PCF[1] && BufValidF && BufAddrF == PCF[FINAL_DATA_WIDTH-1:1] && BufParcelF[1:0] == 2'b11 && CacheHitRawF |->
                                           FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && CacheHitF)
        else uvm_report_error("SVA_FETCH", "buffered straddle did not complete in one access at PC + 2");
    // Covers a buffered straddle completing in one access at PC + 2.
    a_buf_sequential_hit_cover: cover property (PCF[1] && BufValidF && BufAddrF == PCF[FINAL_DATA_WIDTH-1:1] && BufParcelF[1:0] == 2'b11 && CacheHitRawF &&
                                                FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && CacheHitF);
    // Checks that a straddle without a buffered low half takes two accesses, the second at PC + 2.
    a_buf_miss_two_access: assert property ((SplitF && !FlushD |-> !CacheHitF && FetchVAddrF == PCF) and
                                            (SplitF && !FlushD ##1 $stable(PCF) |-> HiFetchF && FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && !SplitF))
        else uvm_report_error("SVA_FETCH", "straddle after a redirect did not take two accesses");
    // Covers a straddle without a buffered low half completing in two accesses.
    a_buf_miss_two_access_cover: cover property (SplitF && !FlushD && !CacheHitF && FetchVAddrF == PCF ##1 $stable(PCF) && HiFetchF && FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2));
    // Checks that a flush clears the parcel buffer.
    a_buf_cleared_on_flush: assert property (FlushD |=> !BufValidF)
        else uvm_report_error("SVA_FETCH", "parcel buffer survived a redirect");
    // Covers a flush clearing a valid parcel buffer.
    a_buf_cleared_on_flush_cover: cover property (FlushD && BufValidF |=> !BufValidF);
    // Checks that a faulting fetch does not fill the parcel buffer.
    a_buf_no_fault_fill: assert property (FetchExcF && !FlushD |=> $stable({BufValidF, BufParcelF, BufAddrF}))
        else uvm_report_error("SVA_FETCH", "parcel buffer filled by a faulting access");
    // Covers a faulting fetch while the parcel buffer is valid.
    a_buf_no_fault_fill_cover: cover property (FetchExcF && !FlushD && BufValidF |=> $stable({BufValidF, BufParcelF, BufAddrF}));
    // Covers a buffered hit combined with a fetch fault.
    c_buf_hit_fault: cover property (HiFetchF && FetchExcF);
    // Covers a buffered hit during an ITLB miss.
    c_buf_hit_itlb_miss: cover property (HiFetchF && ITLBMissF);
    // Checks that ValidD and InstructionD contain no X values.
    a_known: assert property (!$isunknown({IfIdD.ValidD, IfIdD.InstructionD}))
        else uvm_report_error("SVA_FETCH", "X on ValidD/InstructionD");
    // Covers ValidD and InstructionD being known.
    a_known_cover: cover property (!$isunknown({IfIdD.ValidD, IfIdD.InstructionD}));
endmodule

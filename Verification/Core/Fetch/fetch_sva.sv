// =============================================================================
// fetch_sva.sv
// -----------------------------------------------------------------------------
// IF/ID timing assertions, bound by module type (fetch_top, risc_top):
//   bind fetch_stage fetch_sva FetchSva (.*);
// Register contract: reset > flush (NOP bubble) > stall (hold) > advance.
// Translation: an ITLB miss sends no I-cache request (ICache is the fetch_stage
// instance, reached by upward name resolution from the bound instance).
// Parcels (Unpriv §27.1, IALIGN = 16): next sequential PC is PC + 2 for a 16-bit
// instruction, PC + 4 otherwise (checked when the access read data or faulted). The parcel buffer holds the upper parcel of the
// last accessed grain: a 32-bit instruction at PC[1] = 1 whose low half is
// buffered completes in one access at PC + 2; after a redirect the first access
// fills the buffer and holds the pipeline for one cycle. Every redirect clears
// the buffer and a faulting access never fills it.
// Failures go through uvm_report_error so regress.sh counts them.
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module fetch_sva (
    input logic clk, rst,
    input logic StallD, FlushD,
    input logic [FINAL_DATA_WIDTH-1:0] PCF, PCPlus4F, PCPlus4D,
    input logic [INSTR_WIDTH-1:0]      InstructionF, InstructionD,
    input logic ValidD, FetchExcF, FetchExcD,
    input exc_cause_t FetchExcCauseD,

    // ── Parcel buffer ───────────────────────────────────────────────────────────
    input logic CacheHitF, CacheHitRawF, CompressedF, HiFetchF, SplitF,
    input logic [FINAL_DATA_WIDTH-1:0] FetchVAddrF,
    input logic BufValidF,
    input logic [15:0] BufParcelF,
    input logic [FINAL_DATA_WIDTH-1:1] BufAddrF,

    // ── Translation ─────────────────────────────────────────────────────────────
    input vm_mode_t SatpMode,
    input logic ITLBMissF, FetchPageF, TranslateF, ITLBHit, ITLBPageFault, ITLBVAFault,
    input logic RefillI, FaultI, FaultAccI,
    input logic [2:0] RefillLevel
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    a_pc_plus4: assert property (!CompressedF |-> PCPlus4F == PCF + FINAL_DATA_WIDTH'(4))
        else uvm_report_error("SVA_FETCH", "PCPlus4F != PCF + 4 for a 32-bit instruction");
    a_pc_plus4_cover: cover property (!CompressedF && PCPlus4F == PCF + FINAL_DATA_WIDTH'(4));
    a_compressed_step: assert property (1'b1 |-> (PCPlus4F - PCF == FINAL_DATA_WIDTH'(2)) == CompressedF)
        else uvm_report_error("SVA_FETCH", "PCPlus4F - PCF is 2 iff the instruction is compressed");
    a_compressed_step_cover: cover property (CompressedF && PCPlus4F - PCF == FINAL_DATA_WIDTH'(2));
    a_flush: assert property (FlushD |=> !ValidD && InstructionD == 32'h13 && PCPlus4D == '0)
        else uvm_report_error("SVA_FETCH", "FlushD did not leave a NOP bubble in IF/ID");
    a_flush_cover: cover property (FlushD |=> !ValidD && InstructionD == 32'h13 && PCPlus4D == '0);
    a_stall: assert property (StallD && !FlushD |=> $stable(ValidD) && $stable(InstructionD) && $stable(PCPlus4D))
        else uvm_report_error("SVA_FETCH", "IF/ID changed while StallD");
    a_stall_cover: cover property (StallD && !FlushD |=> $stable(ValidD) && $stable(InstructionD) && $stable(PCPlus4D));
    a_advance: assert property (!StallD && !FlushD |=> ValidD && InstructionD == ($past(FetchExcF) ? 32'h13 : $past(InstructionF)) && PCPlus4D == $past(PCPlus4F) &&
                                        FetchExcD == $past(FetchExcF) &&
                                        (!FetchExcD || FetchExcCauseD == ($past(FetchPageF) ? InstrPageFault : InstrAccessFault)))
        else uvm_report_error("SVA_FETCH", "IF/ID did not capture the fetched instruction");
    a_advance_cover: cover property (!StallD && !FlushD |=> ValidD && InstructionD == ($past(FetchExcF) ? 32'h13 : $past(InstructionF)) && PCPlus4D == $past(PCPlus4F));
    c_fetch_exc: cover property (!StallD && !FlushD && FetchExcF |=> FetchExcD);
    a_flush_no_exc: assert property (FlushD |=> !FetchExcD)
        else uvm_report_error("SVA_FETCH", "FlushD left a fetch fault in IF/ID");
    a_no_fetch_on_miss: assert property (ITLBMissF |-> !ICache.CPUReadEn)
        else uvm_report_error("SVA_FETCH", "I-cache request during an ITLB miss");
    a_no_fetch_on_miss_cover: cover property (ITLBMissF && !ICache.CPUReadEn);
    c_itlb_refill: cover property (ITLBMissF && RefillI && RefillLevel == 3'd0 ##1 ITLBHit);
    c_itlb_refill_super: cover property (ITLBMissF && RefillI && RefillLevel != 3'd0 ##1 ITLBHit);
    // Non-canonical PC (Priv §12.4): a page fault with priority, and never a walk
    a_vafault_no_walk: assert property (TranslateF && ITLBVAFault |-> !ITLBMissF)
        else uvm_report_error("SVA_FETCH", "walk requested for a non-canonical PC");
    a_vafault_no_walk_cover: cover property (TranslateF && ITLBVAFault && !ITLBMissF);
    a_vafault_page: assert property (TranslateF && ITLBVAFault |-> FetchPageF && FetchExcF)
        else uvm_report_error("SVA_FETCH", "non-canonical PC is not a fetch page fault");
    a_vafault_page_cover: cover property (TranslateF && ITLBVAFault && FetchPageF && FetchExcF);
    a_vafault_mode: assert property (ITLBVAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_FETCH", "VAFault in Bare mode");
    a_vafault_mode_cover: cover property (ITLBVAFault && SatpMode != Bare);     // never fires on RV32
    c_tlb_page_fault: cover property (!StallD && !FlushD && TranslateF && ITLBHit && ITLBPageFault ##1 FetchExcCauseD == InstrPageFault);
    c_walk_page_fault: cover property (!StallD && !FlushD && FaultI && !FaultAccI ##1 FetchExcCauseD == InstrPageFault);
    c_walk_access_fault: cover property (!StallD && !FlushD && FaultI && FaultAccI ##1 FetchExcD && FetchExcCauseD == InstrAccessFault);
    // Parcel buffer: the low half of the straddle at PC is buffered (PC[1] = 1, buffered address = PC,
    // parcel op = 11): one access, at PC + 2, no hold
    a_buf_sequential_hit: assert property (PCF[1] && BufValidF && BufAddrF == PCF[FINAL_DATA_WIDTH-1:1] && BufParcelF[1:0] == 2'b11 && CacheHitRawF |->
                                           FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && CacheHitF)
        else uvm_report_error("SVA_FETCH", "buffered straddle did not complete in one access at PC + 2");
    a_buf_sequential_hit_cover: cover property (PCF[1] && BufValidF && BufAddrF == PCF[FINAL_DATA_WIDTH-1:1] && BufParcelF[1:0] == 2'b11 && CacheHitRawF &&
                                                FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && CacheHitF);
    // A straddle without its low half buffered: the first access at PC holds the pipeline, the next one (PC held) completes at PC + 2
    a_buf_miss_two_access: assert property ((SplitF && !FlushD |-> !CacheHitF && FetchVAddrF == PCF) and
                                            (SplitF && !FlushD ##1 $stable(PCF) |-> HiFetchF && FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2) && !SplitF))
        else uvm_report_error("SVA_FETCH", "straddle after a redirect did not take two accesses");
    a_buf_miss_two_access_cover: cover property (SplitF && !FlushD && !CacheHitF && FetchVAddrF == PCF ##1 $stable(PCF) && HiFetchF && FetchVAddrF == PCF + FINAL_DATA_WIDTH'(2));
    a_buf_cleared_on_flush: assert property (FlushD |=> !BufValidF)
        else uvm_report_error("SVA_FETCH", "parcel buffer survived a redirect");
    a_buf_cleared_on_flush_cover: cover property (FlushD && BufValidF |=> !BufValidF);
    a_buf_no_fault_fill: assert property (FetchExcF && !FlushD |=> $stable({BufValidF, BufParcelF, BufAddrF}))
        else uvm_report_error("SVA_FETCH", "parcel buffer filled by a faulting access");
    a_buf_no_fault_fill_cover: cover property (FetchExcF && !FlushD && BufValidF |=> $stable({BufValidF, BufParcelF, BufAddrF}));
    c_buf_hit_fault: cover property (HiFetchF && FetchExcF);
    c_buf_hit_itlb_miss: cover property (HiFetchF && ITLBMissF);
    a_known: assert property (!$isunknown({ValidD, InstructionD}))
        else uvm_report_error("SVA_FETCH", "X on ValidD/InstructionD");
    a_known_cover: cover property (!$isunknown({ValidD, InstructionD}));
endmodule

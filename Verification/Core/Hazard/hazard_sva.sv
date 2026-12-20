import uvm_pkg::*;
import shared_pkg::*;

// Used by hazard_top and risc_top via bind.
module hazard_sva (
    input logic StallF, StallD, StallE, StallM, StallW, FlushD, FlushE, FlushM,
    input logic TrapTakenM, SerializeM, FlushW,
    input logic FPUValidE, FPUDoneE, ICacheHit, DCacheHit, FenceIBusyM, FenceIFlush, WfiStallE,
    input logic PTWBusy, ITLBWaitF,
    input logic FpLoadE, FpReadsD,
    input fpr_t RdFE, Rs1FD, Rs2FD, Rs3FD
);
    // Checks the hazard relations below whenever all hazard inputs are known.
    always_comb
        if (!$isunknown({StallF, StallD, StallE, StallM, StallW, FlushD, FlushE, FlushM,
                         FPUValidE, FPUDoneE, ICacheHit, DCacheHit, FenceIBusyM, FenceIFlush, WfiStallE, PTWBusy, ITLBWaitF}))
        begin
            // Stall signals must propagate in order from fetch to write-back.
            a_chain: assert final (StallF == StallD && (StallE -> StallD) && (StallM -> StallE) && StallW == StallM)
                else uvm_report_error("SVA_HAZARD", "stall chain broken");
            // A held decode stage must be paired with a bubble into execute.
            a_bubble_e: assert final ((StallD && !StallE) -> FlushE)
                else uvm_report_error("SVA_HAZARD", "D held while E advances without a bubble in ID/EX");
            // A held execute stage must be paired with a bubble into memory.
            a_bubble_m: assert final ((StallE && !StallM) -> FlushM)
                else uvm_report_error("SVA_HAZARD", "E held while M advances without a bubble in EX/MEM");
            // An FPU operation in execute must hold the pipeline until it completes.
            a_fpu_wait: assert final ((FPUValidE && !FPUDoneE) -> StallE)
                else uvm_report_error("SVA_HAZARD", "FP instruction left EX before done");
            // A cache miss must freeze write-back.
            a_miss_freeze: assert final ((!ICacheHit || !DCacheHit) -> StallW)
                else uvm_report_error("SVA_HAZARD", "cache miss did not freeze the pipeline");
            // A FENCE.I maintenance cycle must freeze write-back.
            a_fence_freeze: assert final (FenceIBusyM -> StallW)
                else uvm_report_error("SVA_HAZARD", "FENCE.I maintenance did not freeze the pipeline");
            // A FENCE.I must flush the younger instructions in decode and execute.
            a_fence_flush: assert final (FenceIFlush -> (FlushD && FlushE))
                else uvm_report_error("SVA_HAZARD", "FENCE.I did not flush younger instructions");
            // A taken trap must squash the memory stage and the younger instructions.
            a_trap_squash: assert final (TrapTakenM -> (FlushW && FlushM && FlushE && FlushD))
                else uvm_report_error("SVA_HAZARD", "trap did not squash M and younger instructions");
            // A serializing instruction in memory must retire while younger instructions are squashed.
            a_serialize: assert final (SerializeM -> (FlushD && FlushE && FlushM && !FlushW))
                else uvm_report_error("SVA_HAZARD", "serialize did not retire M and squash younger instructions");
            // A WFI wait must hold fetch, decode and execute.
            a_wfi_hold: assert final (WfiStallE -> (StallF && StallD && StallE))
                else uvm_report_error("SVA_HAZARD", "WFI wait did not hold F/D/E");
            // A WFI wait must bubble the memory stage unless write-back is frozen.
            a_wfi_bubble: assert final (WfiStallE -> (FlushM == !StallM))
                else uvm_report_error("SVA_HAZARD", "WFI wait: bubble into M wrong (or M bubbled while frozen)");

            // A page-table walk must freeze write-back.
            a_ptw_freeze: assert final (PTWBusy -> StallW)
                else uvm_report_error("SVA_HAZARD", "page-table walk did not freeze the pipeline");
            // An instruction-side TLB wait must hold fetch and decode.
            a_itlb_wait: assert final (ITLBWaitF -> (StallF && StallD))
                else uvm_report_error("SVA_HAZARD", "I-walk wait did not hold F/D");

            // An FP load whose destination a decode-stage FP consumer reads must hold fetch and decode.
            a_fp_load_stall: assert final ((FpLoadE && FpReadsD && (RdFE == Rs1FD || RdFE == Rs2FD || RdFE == Rs3FD)) -> (StallF && StallD))
                else uvm_report_error("SVA_HAZARD", "FLW consumer in D was not held");

            // Cover: a taken trap squashes the memory stage and the younger instructions.
            a_trap_squash_cover:  cover final (TrapTakenM && FlushW && FlushM && FlushE && FlushD);
            // Cover: a serializing instruction retires with younger instructions squashed.
            a_serialize_cover:    cover final (SerializeM && FlushD && FlushE && FlushM && !FlushW);
            // Cover: stalls propagate through all four stages at once.
            a_chain_cover:       cover final (StallD && StallE && StallM && StallW);
            // Cover: a held decode stage with a bubble into execute.
            a_bubble_e_cover:    cover final (StallD && !StallE && FlushE);
            // Cover: a held execute stage with a bubble into memory.
            a_bubble_m_cover:    cover final (StallE && !StallM && FlushM);
            // Cover: an FPU operation holds execute until it completes.
            a_fpu_wait_cover:    cover final (FPUValidE && !FPUDoneE && StallE);
            // Cover: a cache miss freezes write-back.
            a_miss_freeze_cover: cover final ((!ICacheHit || !DCacheHit) && StallW);
            // Cover: a FENCE.I maintenance cycle freezes write-back.
            a_fence_freeze_cover: cover final (FenceIBusyM && StallW);
            // Cover: a FENCE.I flushes decode and execute.
            a_fence_flush_cover: cover final (FenceIFlush && FlushD && FlushE);
            // Cover: a page-table walk freezes write-back.
            a_ptw_freeze_cover:  cover final (PTWBusy && StallW);
            // Cover: an instruction-side TLB wait holds fetch and decode.
            a_itlb_wait_cover:   cover final (ITLBWaitF && StallF && StallD);
            // Cover: an FP load stall with a decode-stage consumer holds fetch and decode.
            a_fp_load_stall_cover: cover final (FpLoadE && FpReadsD && (RdFE == Rs1FD || RdFE == Rs2FD || RdFE == Rs3FD) && StallF && StallD);
            // Cover: a WFI wait holds execute with a bubble into memory.
            a_wfi_hold_cover:    cover final (WfiStallE && StallE && !StallM && FlushM);
            // Cover: a WFI wait with a frozen memory stage.
            a_wfi_freeze_cover:  cover final (WfiStallE && StallM && !FlushM);
        end
endmodule

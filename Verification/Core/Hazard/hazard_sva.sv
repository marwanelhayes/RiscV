import uvm_pkg::*;
import shared_pkg::*;

// Used by hazard_top and risc_top via bind.
module hazard_sva (
    input logic StallF, StallD, StallE, StallM, StallW, FlushD, FlushE, FlushM,
    input logic TrapTakenM, SerializeM, FlushW,
    input logic FPUValidE, FPUDoneE, ICacheHit, DCacheHit, FenceIBusyM, FenceIFlush, WfiStallE,
    input logic PTWBusy, ITLBWaitF,
    input logic FpLoadE, FpReadsD,
    input fpr_t RdFE, Rs1FD, Rs2FD, Rs3FD,
    input gpr_t Rs1E, Rs2E, RdE, Rs1D, Rs2D, RdM, RdW,
    input logic RegWriteM, RegWriteW,
    input fpr_t Rs1FE, Rs2FE, Rs3FE, RdFM, RdFW,
    input logic FPURegWriteM, FPURegWriteW,
    input logic [2:0] ForwardAE, ForwardBE,
    input logic [1:0] ForwardFloatingAE, ForwardFloatingBE, ForwardFloatingCE,
    input selector_t SelectorE,
    input logic PCSrcE, TrapIsSet
);
    logic [4:0] MemHit, WbHit, PriorityOk, WriterOk;
    logic [4:0][2:0] Select;
    logic LoadUse, Killed;

    // Checks the forward selects, the load-use hold and the trap flush rules whenever their inputs are known.
    always_comb
        if (!$isunknown({Rs1E, Rs2E, RdE, Rs1D, Rs2D, RdM, RdW, RegWriteM, RegWriteW, Rs1FE, Rs2FE, Rs3FE, RdFM, RdFW,
                         FPURegWriteM, FPURegWriteW, RdFE, Rs1FD, Rs2FD, Rs3FD, FpLoadE, FpReadsD, SelectorE, PCSrcE,
                         TrapIsSet, TrapTakenM, SerializeM, FenceIFlush, StallF, StallD, StallE, StallM, FlushE, FlushW}))
        begin
            Select = {{1'b0, ForwardFloatingCE}, {1'b0, ForwardFloatingBE}, {1'b0, ForwardFloatingAE}, ForwardBE, ForwardAE};
            MemHit = {FPURegWriteM && RdFM == Rs3FE, FPURegWriteM && RdFM == Rs2FE, FPURegWriteM && RdFM == Rs1FE,
                      RegWriteM && RdM == Rs2E && Rs2E != zero, RegWriteM && RdM == Rs1E && Rs1E != zero};
            WbHit  = {FPURegWriteW && RdFW == Rs3FE, FPURegWriteW && RdFW == Rs2FE, FPURegWriteW && RdFW == Rs1FE,
                      RegWriteW && RdW == Rs2E && Rs2E != zero, RegWriteW && RdW == Rs1E && Rs1E != zero};
            for (int i = 0; i < 5; i++)
            begin
                PriorityOk[i] = (MemHit[i] -> Select[i] == 3'b010) && ((WbHit[i] && !MemHit[i]) -> Select[i] == 3'b001);
                WriterOk[i]   = Select[i] == 3'b000 || (Select[i] == 3'b010 && MemHit[i]) || (Select[i] == 3'b001 && WbHit[i]);
            end
            Killed  = PCSrcE || TrapIsSet || TrapTakenM || SerializeM || FenceIFlush;
            LoadUse = !Killed && ((!FpLoadE && SelectorE == MemToReg && RdE != zero && (RdE == Rs1D || RdE == Rs2D))
                                  || (FpLoadE && FpReadsD && (RdFE == Rs1FD || RdFE == Rs2FD || RdFE == Rs3FD)));

            // An operand must take the MEM result when it matches, otherwise the matching WB result.
            a_fwd_priority: assert final (&PriorityOk)
                else uvm_report_error("SVA_HAZARD", "forward select missed the youngest producer");
            // A forward select must name a stage that writes the source register.
            a_fwd_needs_writer: assert final (&WriterOk)
                else uvm_report_error("SVA_HAZARD", "forward select without a matching writer");
            // The integer register x0 must never be forwarded.
            a_fwd_x0: assert final ((Rs1E == zero -> ForwardAE == 3'b000) && (Rs2E == zero -> ForwardBE == 3'b000))
                else uvm_report_error("SVA_HAZARD", "x0 was forwarded");
            // A live load consumer in decode must be held with a bubble into execute unless execute is held.
            a_load_use: assert final (LoadUse -> (StallF && StallD && (StallE || FlushE)))
                else uvm_report_error("SVA_HAZARD", "load-use consumer was not held with a bubble");
            // Write-back may be flushed only by a taken trap.
            a_flushw_only_trap: assert final (FlushW -> TrapTakenM)
                else uvm_report_error("SVA_HAZARD", "write-back flushed without a taken trap");
            // A trap may be taken only while the memory stage advances.
            a_trap_needs_advance: assert final (TrapTakenM -> !StallM)
                else uvm_report_error("SVA_HAZARD", "trap taken while the memory stage was held");

            // Cover: MEM and WB both match one operand.
            a_fwd_priority_cover:       cover final (|(MemHit & WbHit));
            // Cover: a matching name without a write enable selects no forward.
            a_fwd_needs_writer_cover:   cover final (Rs1E != zero && RdM == Rs1E && RdW == Rs1E && !RegWriteM && !RegWriteW && ForwardAE == 3'b000);
            // Cover: an enabled x0 producer is not forwarded.
            a_fwd_x0_cover:             cover final (Rs1E == zero && RdM == zero && RegWriteM && ForwardAE == 3'b000);
            // Cover: f0 is forwarded from MEM.
            c_fwd_f0:                   cover final (Rs1FE == f0 && RdFM == f0 && FPURegWriteM && ForwardFloatingAE == 2'b10);
            // Cover: a load consumer is held with a bubble into execute.
            a_load_use_cover:           cover final (LoadUse && StallF && StallD && FlushE);
            // Cover: a taken trap flushes write-back.
            a_flushw_only_trap_cover:   cover final (FlushW && TrapTakenM);
            // Cover: a trap is taken while the memory stage advances.
            a_trap_needs_advance_cover: cover final (TrapTakenM && !StallM);
        end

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

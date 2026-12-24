import uvm_pkg::*;
import shared_pkg::*;

// Used by memory_stage via bind in mem_top and risc_top.
module memory_sva
#(
    parameter int PA_W = (FINAL_DATA_WIDTH == 64) ? 64 : 34
) (
    input logic clk, rst,
    input logic StallW, FlushW, TrapPendingM, DataExcM, CPUFlushAll, FenceIM, FenceIBusyM, CPUInvalidateAll, CPUInvalidateDone,
    input logic ValidM, MemReadM, MemWriteM, AmoM, ValidW, RegWriteM, RegWriteW, FPURegWriteW, FpLoadM,
    input logic [FINAL_FLP_WIDTH-1:0] FPUOutW,
    input gpr_t RdM, RdW,
    input logic [FINAL_DATA_WIDTH-1:0] ResultDataM, ReadDataM, ReadDataW, ALUOutM, ALUOutW, DataTvalM,
    input mis_state_t MisState,

    input logic IsLrM, IsScM, IsRmwM,
    input logic CacheReadEnM, CacheWriteEnM, CacheHitC, AccessOkM,
    input logic RmwReadDoneM, AtomicDoneNowM, AmoWritePhase, AtomicDone,
    input logic ResValid,
    input logic [PA_W-1:0] ResAddr, PAddrM,

    input vm_mode_t SatpMode,
    input logic DTLBMissM, DataPageM, DTLBVAFault, MemAccM, TranslateM, PTWBusy, PtwReadEn, PtwAddrFault, ITLBMissF, ITLBWaitF, RefillI, FaultI, FaultAccI, FaultD, FaultAccD,
    input logic [MMU_PA_W-1:0] PtwAddr,

    input amo_op_t AmoOpM,
    input logic [2:0] funct3M,
    input logic [FINAL_DATA_WIDTH-1:0] WriteDataM, AtomicResult, AmoNewM,

    input logic UncachedM, UcBusy, UcDone,
    input logic MAWValid, MAWReady, MWValid, MWReady, MARValid, MARReady,
    input logic [7:0] MAWLen, MARLen,
    input logic [CACHE_AXI_SIZE-1:0] MAWSize, MARSize,
    input logic [FINAL_ADDR_WIDTH-1:0] MAWAddr, MARAddr,
    input logic [FINAL_DATA_WIDTH-1:0] MWData,
    input logic [FINAL_DATA_WIDTH/8-1:0] MWStrb,
    input logic MWLast,
    input logic BusErrM, BusErrHeldM, CacheBusErrC,
    input logic MRRValid, MRReady,
    input axi_resp_t MRRResp
);
    localparam int XLEN = FINAL_DATA_WIDTH;

    // Returns the spec-level AMO result for the operation applied to the old value and rs2 at the access width.
    function automatic logic [XLEN-1:0] amo_x(amo_op_t op, logic [XLEN-1:0] a, b);
        // Selects the AMO result by operation.
        case (op)
            AMO_ADD:  return a + b;
            AMO_XOR:  return a ^ b;
            AMO_AND:  return a & b;
            AMO_OR:   return a | b;
            AMO_MIN:  return ($signed(a) < $signed(b)) ? a : b;
            AMO_MAX:  return ($signed(a) > $signed(b)) ? a : b;
            AMO_MINU: return (a < b) ? a : b;
            AMO_MAXU: return (a > b) ? a : b;
            default:  return b;
        endcase
    endfunction
    // Returns the 32-bit AMO result for the operation applied to the old value and rs2.
    function automatic logic [31:0] amo_w(amo_op_t op, logic [31:0] a, b);
        // Selects the 32-bit AMO result by operation.
        case (op)
            AMO_ADD:  return a + b;
            AMO_XOR:  return a ^ b;
            AMO_AND:  return a & b;
            AMO_OR:   return a | b;
            AMO_MIN:  return ($signed(a) < $signed(b)) ? a : b;
            AMO_MAX:  return ($signed(a) > $signed(b)) ? a : b;
            AMO_MINU: return (a < b) ? a : b;
            AMO_MAXU: return (a > b) ? a : b;
            default:  return b;
        endcase
    endfunction

    logic IsWordM, ScOkM;
    assign IsWordM = (load_store_t'(funct3M) == W);
    assign ScOkM   = ResValid && (ResAddr == PAddrM);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that MEM/WB holds its state while MEM is stalled.
    a_stall: assert property (StallW && !FlushW |=> $stable({ValidW, RdW, RegWriteW, ReadDataW, ALUOutW}))
        else uvm_report_error("SVA_MEMORY", "MEM/WB changed while StallW");
    // Covers a stalled MEM/WB that holds its state.
    a_stall_cover: cover property (StallW && !FlushW |=> $stable({ValidW, RdW, RegWriteW, ReadDataW, ALUOutW}));
    // Checks that MEM/WB captures the MEM outputs when MEM advances.
    a_advance: assert property (!StallW && !FlushW |=> ValidW == $past(ValidM) && RdW == $past(RdM) && RegWriteW == $past(RegWriteM) &&
                                ALUOutW == $past(ALUOutM) && ReadDataW == $past(ResultDataM))
        else uvm_report_error("SVA_MEMORY", "MEM/WB did not capture the MEM result");
    // Covers a MEM/WB capture when MEM advances.
    a_advance_cover: cover property (!StallW && !FlushW |=> ValidW == $past(ValidM) && RdW == $past(RdM) && RegWriteW == $past(RegWriteM) &&
                                ALUOutW == $past(ALUOutM) && ReadDataW == $past(ResultDataM));
    // Checks that a trapping instruction starts no cache access or FENCE.I.
    a_trap_no_access: assert property ((TrapPendingM || DataExcM) |-> !CacheReadEnM && !CacheWriteEnM && !CPUFlushAll && !FenceIBusyM)
        else uvm_report_error("SVA_MEMORY", "trapping instruction started a cache access or FENCE.I");
    // Covers a trapping instruction with no cache access.
    a_trap_no_access_cover: cover property ((TrapPendingM || DataExcM) && !CacheReadEnM && !CacheWriteEnM && !CPUFlushAll && !FenceIBusyM);
    // Checks that a refill bus error is a data access fault until the instruction leaves MEM.
    a_bus_error_fault: assert property (BusErrM |-> DataExcM && !DataPageM ##1 ($past(!StallW) || BusErrM))
        else uvm_report_error("SVA_MEMORY", "refill bus error is not held as a data access fault");
    // Covers a refill bus error that faults its instruction.
    a_bus_error_fault_cover: cover property (BusErrM |-> DataExcM && !DataPageM ##1 ($past(!StallW) || BusErrM));
    // Covers a refill bus error that a stall holds.
    c_bus_error_held: cover property (BusErrHeldM);
    // Checks that a bus error of a page-table read ends the walk with an access fault.
    a_walk_bus_error: assert property (PTWBusy && CacheBusErrC |=> FaultD && FaultAccD || FaultI && FaultAccI)
        else uvm_report_error("SVA_MEMORY", "bus error of a page-table read did not end the walk with an access fault");
    // Covers a bus error of a page-table read.
    a_walk_bus_error_cover: cover property (PTWBusy && CacheBusErrC);
    // Covers a data-exception load.
    c_data_exc_load: cover property (DataExcM && MemReadM);
    // Covers a data-exception store.
    c_data_exc_store: cover property (DataExcM && MemWriteM);
    // Covers a FENCE.I that traps while no flush or fence is busy.
    c_trap_fence: cover property (ValidM && FenceIM && TrapPendingM && !CPUFlushAll && !FenceIBusyM);
    // Checks that a trapping instruction leaves the reservation unchanged.
    a_trap_reservation: assert property ((TrapPendingM || DataExcM) |=> $stable({ResValid, ResAddr}))
        else uvm_report_error("SVA_MEMORY", "trapping instruction changed the reservation");
    // Covers a trap while a reservation is held.
    a_trap_reservation_cover: cover property ((TrapPendingM || DataExcM) && ResValid ##1 ResValid);
    // Checks that a flushed instruction does not reach WB.
    a_flushw: assert property (FlushW |=> !ValidW && !RegWriteW && !FPURegWriteW)
        else uvm_report_error("SVA_MEMORY", "trapping instruction reached WB");
    // Covers a flushed instruction that leaves MEM/WB empty.
    a_flushw_cover: cover property (FlushW ##1 !ValidW && !RegWriteW && !FPURegWriteW);
    // Checks that MEM/WB and atomic control signals carry no X or Z.
    a_known: assert property (!$isunknown({ValidW, RegWriteW, ResValid, AmoWritePhase, AtomicDone}))
        else uvm_report_error("SVA_MEMORY", "X on MEM/WB or atomic control");
    // Covers a cycle with known MEM/WB and atomic control signals.
    a_known_cover: cover property (!$isunknown({ValidW, RegWriteW, ResValid, AmoWritePhase, AtomicDone}));

    // Checks that an AMO* read-modify-write leaves MEM only after its cache write.
    a_rmw_leaves_after_write: assert property ((IsRmwM && !StallW) |-> (AtomicDoneNowM || AtomicDone))
        else uvm_report_error("SVA_MEMORY", "AMO* left MEM without its cache write");
    // Covers an AMO* that completes its write and leaves MEM.
    a_rmw_leaves_after_write_cover: cover property ((IsRmwM && !StallW) |-> (AtomicDoneNowM || AtomicDone));
    // Checks that an AMO* read half is followed by its write half.
    a_rmw_read_then_write: assert property (RmwReadDoneM |=> AmoWritePhase && IsRmwM)
        else uvm_report_error("SVA_MEMORY", "AMO* read half not followed by its write half");
    // Covers an AMO* read half followed by its write half.
    a_rmw_read_then_write_cover: cover property (RmwReadDoneM |=> AmoWritePhase && IsRmwM);
    // Checks that an AMO* write half follows a read half.
    a_rmw_write_after_read: assert property ($rose(AmoWritePhase) |-> $past(RmwReadDoneM))
        else uvm_report_error("SVA_MEMORY", "AMO* write half without a read half");
    // Covers an AMO* write half that follows a read half.
    a_rmw_write_after_read_cover: cover property ($rose(AmoWritePhase) |-> $past(RmwReadDoneM));
    // Checks that an AMO* write half does not read the cache.
    a_rmw_no_read_in_write: assert property ((IsRmwM && AmoWritePhase) |-> !CacheReadEnM)
        else uvm_report_error("SVA_MEMORY", "AMO* write half also reads the cache");
    // Covers an AMO* write half that performs no cache read.
    a_rmw_no_read_in_write_cover: cover property ((IsRmwM && AmoWritePhase) |-> !CacheReadEnM);
    logic AmoRefillError;
    // Flags an error beat in a refill of the AMO* in MEM, which drops the line its write half needs.
    always_ff @(posedge clk or negedge rst)
        if (!rst)
            AmoRefillError <= 1'b0;
        else
            AmoRefillError <= IsRmwM && (AmoRefillError || DCache.beat_error);

    // Checks that no bus transfer starts between the two halves of an AMO* whose refill had no error.
    a_rmw_no_bus_between: assert property ((IsRmwM && AmoWritePhase && !AmoRefillError) |-> !MARValid && !MAWValid)
        else uvm_report_error("SVA_MEMORY", "bus transfer between the halves of an AMO*");
    // Covers an AMO* write half with a quiet bus.
    a_rmw_no_bus_between_cover: cover property ((IsRmwM && AmoWritePhase && !AmoRefillError) |-> !MARValid && !MAWValid);
    // Checks that an AMO* that misses refills its line once.
    a_rmw_one_refill: assert property ((IsRmwM && MARValid && MARReady) |=>
        !$rose(MARValid) throughout (RmwReadDoneM || !IsRmwM)[->1])
        else uvm_report_error("SVA_MEMORY", "second refill for one AMO*");
    // Covers an AMO* refill that ends in its read half.
    a_rmw_one_refill_cover: cover property ((IsRmwM && MARValid && MARReady) ##[1:$] RmwReadDoneM);
    // Checks that a completed SC or AMO* makes no further cache access.
    a_done_no_access: assert property (AtomicDone |-> !(CacheReadEnM || CacheWriteEnM))
        else uvm_report_error("SVA_MEMORY", "SC / AMO* touched the cache again after it was done");
    // Covers a completed SC or AMO* with no further cache access.
    a_done_no_access_cover: cover property (AtomicDone |-> !(CacheReadEnM || CacheWriteEnM));
    // Checks that AtomicDone is set only while MEM/WB is frozen.
    a_done_only_frozen: assert property (AtomicDoneNowM && !StallW |=> !AtomicDone)
        else uvm_report_error("SVA_MEMORY", "AtomicDone set although MEM/WB advanced");
    // Covers an AtomicDone set followed by its clear.
    a_done_only_frozen_cover: cover property (AtomicDoneNowM && !StallW |=> !AtomicDone);
    // Checks that an SC write requires a matching reservation.
    a_sc_needs_reservation: assert property ((IsScM && CacheWriteEnM) |-> (ResValid && (ResAddr == PAddrM)))
        else uvm_report_error("SVA_MEMORY", "SC writes without a matching reservation");
    // Covers an SC write with a matching reservation.
    a_sc_needs_reservation_cover: cover property ((IsScM && CacheWriteEnM) |-> (ResValid && (ResAddr == PAddrM)));
    // Checks that a completed SC clears the reservation.
    a_sc_clears_reservation: assert property ((IsScM && AtomicDoneNowM) |=> !ResValid)
        else uvm_report_error("SVA_MEMORY", "SC did not clear the reservation");
    // Covers an SC that clears the reservation.
    a_sc_clears_reservation_cover: cover property ((IsScM && AtomicDoneNowM) |=> !ResValid);
    // Checks that an LR that hits the cache sets the reservation.
    a_lr_sets_reservation: assert property ((IsLrM && CacheHitC) |=> (ResValid && (ResAddr == $past(PAddrM))))
        else uvm_report_error("SVA_MEMORY", "LR did not register its reservation");
    // Covers an LR that sets the reservation.
    a_lr_sets_reservation_cover: cover property ((IsLrM && CacheHitC) |=> (ResValid && (ResAddr == $past(PAddrM))));
    // Checks that only an LR sets the reservation.
    a_res_only_lr: assert property ($rose(ResValid) |-> $past(IsLrM && CacheHitC))
        else uvm_report_error("SVA_MEMORY", "reservation set by something other than LR");
    // Covers a reservation set by an LR.
    a_res_only_lr_cover: cover property ($rose(ResValid) |-> $past(IsLrM && CacheHitC));

    // Checks that a DTLB miss makes no cache access.
    a_no_access_on_miss: assert property (DTLBMissM |-> !CacheReadEnM && !CacheWriteEnM)
        else uvm_report_error("SVA_MEMORY", "cache access during a DTLB miss");
    // Covers a DTLB miss with no cache access.
    a_no_access_on_miss_cover: cover property (DTLBMissM && !CacheReadEnM && !CacheWriteEnM);
    // Checks that the walker owns the D-cache port while PTWBusy.
    a_ptw_owns_port: assert property (PTWBusy |-> !DCache.CPUWriteEn && (DCache.CPUReadEn == PtwReadEn) &&
                                                (DCache.CPUAddr == PtwAddr[FINAL_ADDR_WIDTH-1:0]))
        else uvm_report_error("SVA_MEMORY", "D-cache port carries more than the walker while PTWBusy");
    // Covers a walker read on the D-cache port that hits.
    a_ptw_owns_port_cover: cover property (PTWBusy && PtwReadEn && DCache.CacheHit);
    // Checks that a page-table walk ends within 1000 cycles.
    a_walk_ends: assert property ($rose(PTWBusy) |-> ##[1:1000] !PTWBusy)
        else uvm_report_error("SVA_MEMORY", "walk did not end within 1000 cycles");
    // Covers the end of a page-table walk.
    a_walk_ends_cover: cover property ($fell(PTWBusy));
    // Checks that an instruction-side walk answers the fetch stage with a refill or a fault.
    a_i_walk_answer: assert property ($rose(PTWBusy) && ITLBMissF && !DTLBMissM |-> ##[1:1000] (RefillI || FaultI))
        else uvm_report_error("SVA_MEMORY", "instruction walk gave no refill and no fault within 1000 cycles");
    // Covers the answer of an instruction-side walk.
    a_i_walk_answer_cover: cover property (RefillI || $rose(FaultI));
    // Covers a data-side walk that starts on a DTLB miss.
    c_d_walk: cover property ($rose(PTWBusy) && DTLBMissM);
    // Covers an instruction-side walk that starts on an ITLB miss.
    c_i_walk: cover property ($rose(PTWBusy) && ITLBMissF && !DTLBMissM);
    // Covers an instruction fetch that waits on the ITLB.
    c_itlb_wait: cover property (ITLBWaitF);
    // Covers a walk with a PTE address access fault.
    c_pte_access_fault: cover property (PTWBusy && PtwAddrFault);
    // Covers an instruction-side refill.
    c_i_refill: cover property (RefillI);
    // Covers an instruction fetch that faults with a page fault.
    c_i_fault_page: cover property ($rose(FaultI) && !FaultAccI);
    // Covers an instruction fetch that faults with an access fault.
    c_i_fault_access: cover property ($rose(FaultI) && FaultAccI);
    // Checks that a PTE read is checked as an S-mode load of the PTE size, 4 B on RV32 and 8 B on RV64.
    a_pte_size: assert property (PTWBusy |-> DataPmp.ExtraGrains == 2'(FINAL_DATA_WIDTH == 64))
        else uvm_report_error("SVA_MEMORY", "PTE read PMP check is not the PTE size (8 B on RV64)");
    // Covers a PTE read with the PTE-size PMP check.
    a_pte_size_cover: cover property (PTWBusy && DataPmp.ExtraGrains == 2'(FINAL_DATA_WIDTH == 64));
    // Checks that a PTE address is aligned to the PTE size.
    a_pte_aligned: assert property (PtwReadEn |-> PtwAddr[MMU_PTE_OFF_W-1:0] == '0)
        else uvm_report_error("SVA_MEMORY", "PTE address not aligned to the PTE size");
    // Covers an aligned PTE read.
    a_pte_aligned_cover: cover property (PtwReadEn && PtwAddr[MMU_PTE_OFF_W-1:0] == '0);
    // Checks that a non-canonical address raises a page fault and never starts a walk.
    a_vafault_no_walk: assert property (MemAccM && TranslateM && DTLBVAFault |-> !DTLBMissM)
        else uvm_report_error("SVA_MEMORY", "walk requested for a non-canonical address");
    // Covers a non-canonical address that does not walk.
    a_vafault_no_walk_cover: cover property (MemAccM && TranslateM && DTLBVAFault && !DTLBMissM);
    // Checks that a non-canonical address is a data page fault.
    a_vafault_page: assert property (MemAccM && TranslateM && DTLBVAFault |-> DataPageM && DataExcM)
        else uvm_report_error("SVA_MEMORY", "non-canonical address is not a data page fault");
    // Covers a non-canonical address that raises a data page fault.
    a_vafault_page_cover: cover property (MemAccM && TranslateM && DTLBVAFault && DataPageM && DataExcM);
    // Checks that a VA fault does not occur in Bare mode.
    a_vafault_mode: assert property (DTLBVAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_MEMORY", "VAFault in Bare mode");
    // Covers a VA fault in a translated mode.
    a_vafault_mode_cover: cover property (DTLBVAFault && SatpMode != Bare);
    // Covers a non-canonical load.
    c_vafault_load: cover property (MemAccM && TranslateM && DTLBVAFault && !MemWriteM);
    // Covers a non-canonical store.
    c_vafault_store: cover property (MemAccM && TranslateM && DTLBVAFault && MemWriteM);
    // Covers a data page fault on a load.
    c_data_page_load: cover property (DataPageM && !MemWriteM);
    // Covers a data page fault on a store.
    c_data_page_store: cover property (DataPageM && MemWriteM);

    // Checks that an AMO* write value equals the operation applied to the old value and rs2.
    a_amo_value: assert property ((IsRmwM && AmoWritePhase) |->
                                  (IsWordM ? (AmoNewM[31:0] == amo_w(AmoOpM, AtomicResult[31:0], WriteDataM[31:0]))
                                           : (AmoNewM == amo_x(AmoOpM, AtomicResult, WriteDataM))))
        else uvm_report_error("SVA_MEMORY", "amo_unit write value does not match op(old, rs2)");
    // Covers an AMO* write-value check in the write phase.
    a_amo_value_cover: cover property ((IsRmwM && AmoWritePhase) |->
                                  (IsWordM ? (AmoNewM[31:0] == amo_w(AmoOpM, AtomicResult[31:0], WriteDataM[31:0]))
                                           : (AmoNewM == amo_x(AmoOpM, AtomicResult, WriteDataM))));
    // Checks that an AMO* rd is the old memory value.
    a_amo_rd_old: assert property ((IsRmwM && AmoWritePhase) |-> ResultDataM == AtomicResult)
        else uvm_report_error("SVA_MEMORY", "AMO* rd is not the old memory value");
    // Covers an AMO* rd equal to the old memory value.
    a_amo_rd_old_cover: cover property ((IsRmwM && AmoWritePhase) |-> ResultDataM == AtomicResult);
    // Checks that SC rd is 0 on success and 1 on failure.
    a_sc_result: assert property ((IsScM && !AtomicDone) |-> ResultDataM == XLEN'(!ScOkM))
        else uvm_report_error("SVA_MEMORY", "SC rd is not 0 on success / 1 on failure");
    // Covers an SC result check.
    a_sc_result_cover: cover property ((IsScM && !AtomicDone) |-> ResultDataM == XLEN'(!ScOkM));
    // Checks that a failed SC does not write the cache.
    a_sc_fail_no_write: assert property ((IsScM && !ScOkM) |-> !CacheWriteEnM)
        else uvm_report_error("SVA_MEMORY", "failed SC wrote the cache");
    // Covers a failed SC that does not write.
    a_sc_fail_no_write_cover: cover property ((IsScM && !ScOkM) |-> !CacheWriteEnM);

    localparam amo_op_t RMW_OPS [9] = '{AMO_SWAP, AMO_ADD, AMO_XOR, AMO_AND, AMO_OR,
                                         AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU};
    for (genvar i = 0; i < 9; i++) begin : g_amo_op
        // Covers completion of each RMW operation.
        c_amo_op_done: cover property (IsRmwM && AtomicDoneNowM && AmoOpM == RMW_OPS[i]);
    end
    // Covers a successful SC completion.
    c_sc_success: cover property (IsScM && AtomicDoneNowM && ScOkM);
    // Covers a failed SC completion.
    c_sc_fail: cover property (IsScM && AtomicDoneNowM && !ScOkM);
    // Covers an atomic completion during a stall followed by AtomicDone.
    c_atomic_frozen: cover property (AtomicDoneNowM && StallW ##1 AtomicDone);

    logic FlushSeen;
    // Remembers that the D-cache flush of the running FENCE.I completed.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst || !FenceIBusyM)
            FlushSeen <= 1'b0;
        else if (DCache.CPUFlushDone)
            FlushSeen <= 1'b1;
    end

    // Checks that the D-cache flush starts with FENCE.I busy.
    a_fencei_flush_busy: assert property (CPUFlushAll |-> FenceIBusyM)
        else uvm_report_error("SVA_MEMORY", "D-cache flush without FenceIBusyM");
    // Covers a D-cache flush while FENCE.I is busy.
    a_fencei_flush_busy_cover: cover property (CPUFlushAll && FenceIBusyM);
    // Checks that the I-cache is invalidated only after the D-cache flush completed.
    a_fencei_flush_first: assert property (CPUInvalidateAll |-> (FlushSeen || DCache.CPUFlushDone))
        else uvm_report_error("SVA_MEMORY", "I-cache invalidate before the D-cache flush completed");
    // Covers an I-cache invalidate after a completed flush.
    a_fencei_flush_first_cover: cover property (CPUInvalidateAll && (FlushSeen || DCache.CPUFlushDone));
    // Checks that FENCE.I stays busy until the invalidate completes.
    a_fencei_release: assert property ($fell(FenceIBusyM) && $past(rst) |-> (CPUInvalidateDone || $past(CPUInvalidateDone)))
        else uvm_report_error("SVA_MEMORY", "FENCE.I released before CPUInvalidateDone");
    // Covers a FENCE.I released by the completed invalidate.
    a_fencei_release_cover: cover property ($fell(FenceIBusyM) && (CPUInvalidateDone || $past(CPUInvalidateDone)));
    // Checks that no memory access starts while FENCE.I is busy.
    a_fencei_no_access: assert property (FenceIBusyM |-> !CacheReadEnM && !CacheWriteEnM && !UcBusy)
        else uvm_report_error("SVA_MEMORY", "memory access during FENCE.I");
    // Covers a busy FENCE.I with no memory access.
    a_fencei_no_access_cover: cover property (FenceIBusyM && !CacheReadEnM && !CacheWriteEnM && !UcBusy);

    logic [1:0] AmoArCnt;
    // Counts the refill requests of the AMO* in MEM, and clears the count when MEM advances or a refill gets an error response.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst || !StallW || (MRRValid && MRReady && (MRRResp != AXI_OKAY)))
            AmoArCnt <= '0;
        else if (IsRmwM && !PTWBusy && MARValid && MARReady && AmoArCnt != 2'd3)
            AmoArCnt <= AmoArCnt + 1'b1;
    end

    // Checks that an AMO* miss refills its line only once.
    a_amo_one_refill: assert property (IsRmwM && !PTWBusy && MARValid && MARReady |-> AmoArCnt == 2'd0)
        else uvm_report_error("SVA_MEMORY", "AMO* refilled more than once");
    // Covers the single refill of an AMO*.
    a_amo_one_refill_cover: cover property (IsRmwM && !PTWBusy && MARValid && MARReady && AmoArCnt == 2'd0);
    // Checks that no AXI write starts between the read half and the write half of an AMO*.
    a_amo_no_write_between: assert property (RmwReadDoneM || AmoWritePhase |-> !MAWValid)
        else uvm_report_error("SVA_MEMORY", "AXI write between the halves of an AMO*");
    // Covers the halves of an AMO* with no AXI write.
    a_amo_no_write_between_cover: cover property ((RmwReadDoneM || AmoWritePhase) && !MAWValid);
    // Covers an AMO* that writes back a dirty victim.
    c_amo_dirty_miss: cover property (IsRmwM && !PTWBusy && MAWValid && MAWReady);

    localparam int BYTE_OFF_W = $clog2(XLEN / 8);
    logic [1:0] ArCnt, AwCnt, WCnt;
    logic [BYTE_OFF_W-1:0] UcOff;
    logic [XLEN-1:0] UcMask;
    logic [XLEN/8-1:0] UcStrb;
    assign UcOff  = PAddrM[BYTE_OFF_W-1:0];
    assign UcMask = (funct3M[1:0] == 2'd3) ? '1 : ((XLEN'(1) << (8 << funct3M[1:0])) - XLEN'(1));
    assign UcStrb = ((funct3M[1:0] == 2'd3) ? {(XLEN/8){1'b1}} : ((XLEN/8)'(1) << (1 << funct3M[1:0])) - (XLEN/8)'(1)) << UcOff;

    // Counts the AR, AW and W handshakes of the uncached port, and clears the counts on reset or when the port is idle.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst || !UcBusy)
        begin
            ArCnt <= '0;
            AwCnt <= '0;
            WCnt <= '0;
        end
        else
        begin
            if (MARValid && MARReady)
                ArCnt <= ArCnt + 1'b1;
            if (MAWValid && MAWReady)
                AwCnt <= AwCnt + 1'b1;
            if (MWValid && MWReady)
                WCnt <= WCnt + 1'b1;
        end
    end

    // Checks that an uncached access does not reach the cache port.
    a_uc_no_cache: assert property (UncachedM |-> !DCache.CPUReadEn && !DCache.CPUWriteEn)
        else uvm_report_error("SVA_MEMORY", "uncached access reached the cache CPU port");
    // Covers an uncached access that bypasses the cache port.
    a_uc_no_cache_cover: cover property (UncachedM && !DCache.CPUReadEn && !DCache.CPUWriteEn);
    // Checks that an uncached access issues exactly one AR, or one AW and one W, when done.
    a_uc_one_beat: assert property (UcDone |-> MemWriteM ? (AwCnt == 2'd1 && WCnt == 2'd1 && ArCnt == 2'd0)
                                                         : (ArCnt == 2'd1 && AwCnt == 2'd0 && WCnt == 2'd0))
        else uvm_report_error("SVA_MEMORY", "uncached access is not exactly one AR or one AW + W");
    // Covers an uncached access completed as one beat.
    a_uc_one_beat_cover: cover property (UcDone && (MemWriteM ? (AwCnt == 2'd1 && WCnt == 2'd1 && ArCnt == 2'd0)
                                                              : (ArCnt == 2'd1 && AwCnt == 2'd0 && WCnt == 2'd0)));
    // Checks that the uncached port issues no second beat.
    a_uc_no_second: assert property (UcBusy |-> ArCnt < 2'd2 && AwCnt < 2'd2 && WCnt < 2'd2)
        else uvm_report_error("SVA_MEMORY", "uncached access issued a second beat");
    // Covers an uncached port with fewer than two beats issued.
    a_uc_no_second_cover: cover property (UcBusy && ArCnt < 2'd2 && AwCnt < 2'd2 && WCnt < 2'd2);
    // Checks that uncached AXI bursts have length 0.
    a_uc_len: assert property (UcBusy && (MARValid || MAWValid) |-> (MARValid ? MARLen == 8'd0 : MAWLen == 8'd0))
        else uvm_report_error("SVA_MEMORY", "uncached AxLEN is not 0");
    // Covers an uncached AR with length 0.
    a_uc_len_cover_ar: cover property (UcBusy && MARValid && MARLen == 8'd0);
    // Covers an uncached AW with length 0.
    a_uc_len_cover_aw: cover property (UcBusy && MAWValid && MAWLen == 8'd0);
    // Checks that an uncached AR carries the exact address and access size.
    a_uc_read_addr: assert property (UcBusy && MARValid |-> MARAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                                            MARSize == CACHE_AXI_SIZE'(funct3M[1:0]))
        else uvm_report_error("SVA_MEMORY", "uncached AR is not the exact address / access size");
    // Covers an uncached AR with the exact address and size.
    a_uc_read_addr_cover: cover property (UcBusy && MARValid && MARAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                          MARSize == CACHE_AXI_SIZE'(funct3M[1:0]));
    // Checks that an uncached AW carries the exact address and access size.
    a_uc_write_addr: assert property (UcBusy && MAWValid |-> MAWAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                                             MAWSize == CACHE_AXI_SIZE'(funct3M[1:0]))
        else uvm_report_error("SVA_MEMORY", "uncached AW is not the exact address / access size");
    // Covers an uncached AW with the exact address and size.
    a_uc_write_addr_cover: cover property (UcBusy && MAWValid && MAWAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                           MAWSize == CACHE_AXI_SIZE'(funct3M[1:0]));
    // Checks that an uncached W carries the byte enables and store data.
    a_uc_write_data: assert property (UcBusy && MWValid |-> MWStrb == UcStrb && MWLast &&
                                      ((MWData >> (8 * UcOff)) & UcMask) == (WriteDataM & UcMask))
        else uvm_report_error("SVA_MEMORY", "uncached W is not the byte enables / store data");
    // Covers an uncached W with the byte enables and store data.
    a_uc_write_data_cover: cover property (UcBusy && MWValid && MWStrb == UcStrb && MWLast &&
                                           ((MWData >> (8 * UcOff)) & UcMask) == (WriteDataM & UcMask));
    // Checks that the D-cache is idle while the uncached port owns the bus.
    a_uc_cache_idle: assert property (UcBusy |-> DCache.state == AXI_IDLE)
        else uvm_report_error("SVA_MEMORY", "cache not AXI_IDLE while the uncached port owns the bus");
    // Covers an uncached access with the D-cache idle.
    a_uc_cache_idle_cover: cover property (UcBusy && DCache.state == AXI_IDLE);
    // Checks that UcDone holds while MEM is stalled.
    a_uc_done_held: assert property (UcDone && StallW |=> UcDone)
        else uvm_report_error("SVA_MEMORY", "uncached Done dropped while MEM is frozen");
    // Covers UcDone held across a stall.
    a_uc_done_held_cover: cover property (UcDone && StallW ##1 UcDone);
    // Checks that the uncached port is released once MEM advances.
    a_uc_done_release: assert property (UcDone && !StallW |=> !UcBusy)
        else uvm_report_error("SVA_MEMORY", "uncached port busy after MEM advanced");
    // Covers the uncached port released after MEM advances.
    a_uc_done_release_cover: cover property (UcDone && !StallW ##1 !UcBusy);
    // Covers an uncached load completion.
    c_uc_load: cover property (UcDone && MemReadM);
    // Covers an uncached store completion.
    c_uc_store: cover property (UcDone && MemWriteM);
    // Covers an uncached completion held by a stall and then released.
    c_uc_freeze: cover property (UcDone && StallW ##1 UcDone && !StallW);

    localparam int DATA_BYTES = XLEN / 8;
    logic [3:0] SizeBytes;
    logic CrossWord;
    logic Misaligned;
    logic [XLEN-1:0] HiWordVAddr;
    // Computes the access size, the word-crossing flag, the misalignment flag, and the high-word address.
    always_comb
    begin
        SizeBytes   = 4'd1 << funct3M[1:0];
        CrossWord   = MemAccM && !AmoM && ((5'(ALUOutM[BYTE_OFF_W-1:0]) + 5'(SizeBytes)) > 5'(DATA_BYTES));
        Misaligned  = (ALUOutM[2:0] & 3'(SizeBytes - 4'd1)) != 3'd0;
        HiWordVAddr = {ALUOutM[XLEN-1:BYTE_OFF_W] + 1'b1, BYTE_OFF_W'(0)};
    end

    // Checks that a crossing store does not write the cache during its low-part check, because the high part must pass first.
    a_mis_no_early_write: assert property ((CrossWord && MemWriteM && MisState == MisLo) |-> !DCache.CPUWriteEn)
        else uvm_report_error("SVA_MEMORY", "crossing store wrote the cache before its high part was checked");
    // Covers a crossing store that reaches its low-part check without writing.
    a_mis_no_early_write_cover: cover property (CrossWord && MemWriteM && MisState == MisLo && AccessOkM && !DCache.CPUWriteEn);

    // Checks that a crossing access leaves MEM only after its last part, in the order low, high, then store low-part write.
    a_mis_access_count: assert property ((CrossWord && !DataExcM && !StallW) |->
                                         ((MemWriteM && MisState == MisLoWr) || (!MemWriteM && MisState == MisHi)))
        else uvm_report_error("SVA_MEMORY", "crossing access left MEM before all its parts ran");
    // Covers a crossing access in its last part.
    a_mis_access_count_cover: cover property (CrossWord && !DataExcM && !StallW &&
                                              ((MemWriteM && MisState == MisLoWr) || (!MemWriteM && MisState == MisHi)));
    // Covers a crossing load that completes in the high part.
    c_mis_load_done: cover property (CrossWord && !DataExcM && !StallW && !MemWriteM && MisState == MisHi);
    // Covers a crossing store that completes in the low-part write.
    c_mis_store_done: cover property (CrossWord && !DataExcM && !StallW && MemWriteM && MisState == MisLoWr);
    // Checks that the high part does not run after the store low-part write.
    a_mis_order_hi: assert property (MisState == MisHi |-> $past(MisState) != MisLoWr)
        else uvm_report_error("SVA_MEMORY", "high part ran after the store low-part write");
    // Covers a high part that follows the low part.
    a_mis_order_hi_cover: cover property (MisState == MisHi && $past(MisState) == MisLo);
    // Checks that the store low-part write does not run before the high part.
    a_mis_order_lowr: assert property (MisState == MisLoWr |-> $past(MisState) != MisLo)
        else uvm_report_error("SVA_MEMORY", "store low-part write ran before the high part");
    // Covers a store low-part write that follows the high part.
    a_mis_order_lowr_cover: cover property (MisState == MisLoWr && $past(MisState) == MisHi);

    // Checks that a misaligned access never reaches the uncached port or its AXI address, because it faults instead.
    a_mis_not_io: assert property ((MemAccM && UncachedM) |-> !Misaligned)
        else uvm_report_error("SVA_MEMORY", "misaligned access reached the uncached port");
    // Covers a non-misaligned uncached access.
    a_mis_not_io_cover: cover property (MemAccM && UncachedM && !Misaligned);
    // Checks that no misaligned access is issued on the uncached AXI port.
    a_mis_not_io_axi: assert property ((MemAccM && UcBusy && (MARValid || MAWValid)) |-> !Misaligned)
        else uvm_report_error("SVA_MEMORY", "misaligned access issued on the uncached AXI port");
    // Covers an aligned access on the uncached AXI port.
    a_mis_not_io_axi_cover: cover property (MemAccM && UcBusy && (MARValid || MAWValid) && !Misaligned);

    // Checks that a high-part fault reports the first byte of the next word.
    a_mis_tval: assert property ((CrossWord && DataExcM && MisState == MisHi) |-> DataTvalM == HiWordVAddr)
        else uvm_report_error("SVA_MEMORY", "high-part fault does not report the first byte of the next word");
    // Covers a high-part fault that reports the next word.
    a_mis_tval_cover: cover property (CrossWord && DataExcM && MisState == MisHi && DataTvalM == HiWordVAddr);
    // Checks that a low-part fault reports the access address.
    a_mis_tval_lo: assert property ((DataExcM && MisState != MisHi) |-> DataTvalM == ALUOutM)
        else uvm_report_error("SVA_MEMORY", "low-part fault does not report the access address");
    // Covers a low-part fault that reports the access address.
    a_mis_tval_lo_cover: cover property (DataExcM && MisState != MisHi && DataTvalM == ALUOutM);

    // Checks that FLW writes the NaN-boxed loaded word, not the FPU result, to the FPR value in W.
    a_flw_word: assert property (!StallW && !FlushW && FpLoadM && (load_store_t'(funct3M) == W) |=>
                                 FPUOutW == {32'hFFFF_FFFF, $past(ResultDataM[31:0])})
        else uvm_report_error("SVA_MEMORY", "FLW did not write the NaN-boxed loaded word into FPUOutW");
    // Covers an FLW that writes the loaded word to FPUOutW.
    a_flw_word_cover: cover property (!StallW && !FlushW && FpLoadM && (load_store_t'(funct3M) == W) ##1
                                      FPUOutW == {32'hFFFF_FFFF, $past(ResultDataM[31:0])});

    logic [63:0] FldM;
    // Selects the FLD source value, using the high word on 32-bit when the second part runs.
    always_comb
    begin
        FldM = 64'(ResultDataM);
        if((FINAL_DATA_WIDTH == 32) && (MisState == MisHi))
        begin
            FldM = {ReadDataM[31:0], ResultDataM[31:0]};
        end
    end
    // Checks that a faulting FP load does not commit an FPR write, since a failed first beat has no high word.
    a_fld_fault: assert property (ValidM && DataExcM && FpLoadM && !StallW |=> !(ValidW && FPURegWriteW))
        else uvm_report_error("SVA_MEMORY", "faulting FP load wrote an FPR");
    // Covers an FP load that faults in its low part.
    c_fld_fault_low: cover property (ValidM && DataExcM && FpLoadM && (MisState == MisLo));
    // Covers an FP load that faults in its high part.
    c_fld_fault_high: cover property (ValidM && DataExcM && FpLoadM && (MisState == MisHi));
    // Checks that FLD writes the loaded doubleword to FPUOutW.
    a_fld_word: assert property (!StallW && !FlushW && FpLoadM && (load_store_t'(funct3M) == D) |=> FPUOutW == $past(FldM))
        else uvm_report_error("SVA_MEMORY", "FLD did not write the loaded doubleword into FPUOutW");
    // Covers an FLD that writes the loaded doubleword.
    a_fld_word_cover: cover property (!StallW && !FlushW && FpLoadM && (load_store_t'(funct3M) == D) ##1 FPUOutW == $past(FldM));
endmodule

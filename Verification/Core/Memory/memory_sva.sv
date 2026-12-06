// =============================================================================
// memory_sva.sv
// -----------------------------------------------------------------------------
// MEM/WB timing assertions, bound by module type (mem_top, risc_top):
//   bind memory_stage memory_sva MemorySva (.*);
// D-cache timing lives in cache_sva.sv.
//
// A extension (memory_stage header): reservation set/clear, AMO* read-then-
// write sequencing, "an SC / AMO* touches the cache exactly once", the SC
// status result and the amo_unit write value (checked against a spec-level
// reference: .W ops on the low 32 bits, .D ops on the full XLEN).
//
// Sv32: a DTLB miss makes no cache access; while the walker is busy the
// D-cache CPU port (DCache, the memory_stage instance, reached by upward name
// resolution) carries only its PTE reads; a walk ends. The reservation holds
// the physical address (PAddrM).
//
// Misaligned loads and stores (Unpriv §2.6): a crossing store writes nothing until its high part has passed, a
// crossing access visits its parts in order and leaves MEM from the last one, the uncached port never sees a
// misaligned access, and a fault on the high part reports the first byte of the next word in tval (Priv §3.1.16).
//
// Uncached (I/O) path: an uncached access never touches the cache CPU port, is exactly one AXI beat
// (one AR for a load, one AW + one W for a store, AxLEN 0, exact address, AxSIZE = access size,
// WSTRB = byte enables), runs only while the cache is AXI_IDLE, and its Done is held until MEM advances.
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module memory_sva
#(
    parameter int PA_W = (FINAL_DATA_WIDTH == 64) ? 64 : 34     // memory_stage PA_W
) (
    input logic clk, rst,
    input logic StallW, FlushW, TrapPendingM, DataExcM, CPUFlushAll, FenceIM, FenceIBusyM,
    input logic ValidM, MemReadM, MemWriteM, AmoM, ValidW, RegWriteM, RegWriteW, FPURegWriteW, FpLoadM,
    input logic [FINAL_FLP_WIDTH-1:0] FPUOutW,
    input gpr_t RdM, RdW,
    input logic [FINAL_DATA_WIDTH-1:0] ResultDataM, ReadDataW, ALUOutM, ALUOutW, DataTvalM,
    input mis_state_t MisState,

    // ── A extension ─────────────────────────────────────────────────────────────
    input logic IsLrM, IsScM, IsRmwM,
    input logic CacheReadEnM, CacheWriteEnM, CacheHitC, AccessOkM,
    input logic RmwReadDoneM, AtomicDoneNowM, AmoWritePhase, AtomicDone,
    input logic ResValid,
    input logic [PA_W-1:0] ResAddr, PAddrM,

    // ── Translation ─────────────────────────────────────────────────────────────
    input vm_mode_t SatpMode,
    input logic DTLBMissM, DataPageM, DTLBVAFault, MemAccM, TranslateM, PTWBusy, PtwReadEn, PtwAddrFault, ITLBMissF, ITLBWaitF, RefillI, FaultI, FaultAccI,
    input logic [MMU_PA_W-1:0] PtwAddr,

    // ── amo_unit ────────────────────────────────────────────────────────────────
    input amo_op_t AmoOpM,
    input logic [2:0] funct3M,
    input logic [FINAL_DATA_WIDTH-1:0] WriteDataM, AtomicResult, AmoNewM,

    // ── Uncached port and the D AXI master ──────────────────────────────────────
    input logic UncachedM, UcBusy, UcDone,
    input logic MAWValid, MAWReady, MWValid, MWReady, MARValid, MARReady,
    input logic [7:0] MAWLen, MARLen,
    input logic [CACHE_AXI_SIZE-1:0] MAWSize, MARSize,
    input logic [FINAL_ADDR_WIDTH-1:0] MAWAddr, MARAddr,
    input logic [FINAL_DATA_WIDTH-1:0] MWData,
    input logic [FINAL_DATA_WIDTH/8-1:0] MWStrb,
    input logic MWLast
);
    localparam int XLEN = FINAL_DATA_WIDTH;

    // Spec-level AMO* value: op(old memory value, rs2) at the access width
    function automatic logic [XLEN-1:0] amo_x(amo_op_t op, logic [XLEN-1:0] a, b);
        case (op)
            AMO_ADD:  return a + b;
            AMO_XOR:  return a ^ b;
            AMO_AND:  return a & b;
            AMO_OR:   return a | b;
            AMO_MIN:  return ($signed(a) < $signed(b)) ? a : b;
            AMO_MAX:  return ($signed(a) > $signed(b)) ? a : b;
            AMO_MINU: return (a < b) ? a : b;
            AMO_MAXU: return (a > b) ? a : b;
            default:  return b;                                 // AMO_SWAP
        endcase
    endfunction
    function automatic logic [31:0] amo_w(amo_op_t op, logic [31:0] a, b);
        case (op)
            AMO_ADD:  return a + b;
            AMO_XOR:  return a ^ b;
            AMO_AND:  return a & b;
            AMO_OR:   return a | b;
            AMO_MIN:  return ($signed(a) < $signed(b)) ? a : b;
            AMO_MAX:  return ($signed(a) > $signed(b)) ? a : b;
            AMO_MINU: return (a < b) ? a : b;
            AMO_MAXU: return (a > b) ? a : b;
            default:  return b;                                 // AMO_SWAP
        endcase
    endfunction

    logic IsWordM, ScOkM;
    assign IsWordM = (load_store_t'(funct3M) == W);
    assign ScOkM   = ResValid && (ResAddr == PAddrM);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    a_stall: assert property (StallW && !FlushW |=> $stable({ValidW, RdW, RegWriteW, ReadDataW, ALUOutW}))
        else uvm_report_error("SVA_MEMORY", "MEM/WB changed while StallW");
    a_stall_cover: cover property (StallW && !FlushW |=> $stable({ValidW, RdW, RegWriteW, ReadDataW, ALUOutW}));
    a_advance: assert property (!StallW && !FlushW |=> ValidW == $past(ValidM) && RdW == $past(RdM) && RegWriteW == $past(RegWriteM) &&
                                ALUOutW == $past(ALUOutM) && ReadDataW == $past(ResultDataM))
        else uvm_report_error("SVA_MEMORY", "MEM/WB did not capture the MEM result");
    a_advance_cover: cover property (!StallW && !FlushW |=> ValidW == $past(ValidM) && RdW == $past(RdM) && RegWriteW == $past(RegWriteM) &&
                                ALUOutW == $past(ALUOutM) && ReadDataW == $past(ResultDataM));
    a_trap_no_access: assert property ((TrapPendingM || DataExcM) |-> !CacheReadEnM && !CacheWriteEnM && !CPUFlushAll && !FenceIBusyM)
        else uvm_report_error("SVA_MEMORY", "trapping instruction started a cache access or FENCE.I");
    a_trap_no_access_cover: cover property ((TrapPendingM || DataExcM) && !CacheReadEnM && !CacheWriteEnM && !CPUFlushAll && !FenceIBusyM);
    c_data_exc_load: cover property (DataExcM && MemReadM);
    c_data_exc_store: cover property (DataExcM && MemWriteM);
    c_trap_fence: cover property (ValidM && FenceIM && TrapPendingM && !CPUFlushAll && !FenceIBusyM);
    a_trap_reservation: assert property ((TrapPendingM || DataExcM) |=> $stable({ResValid, ResAddr}))
        else uvm_report_error("SVA_MEMORY", "trapping instruction changed the reservation");
    a_flushw: assert property (FlushW |=> !ValidW && !RegWriteW && !FPURegWriteW)
        else uvm_report_error("SVA_MEMORY", "trapping instruction reached WB");
    a_flushw_cover: cover property (FlushW ##1 !ValidW && !RegWriteW && !FPURegWriteW);
    a_known: assert property (!$isunknown({ValidW, RegWriteW, ResValid, AmoWritePhase, AtomicDone}))
        else uvm_report_error("SVA_MEMORY", "X on MEM/WB or atomic control");
    a_known_cover: cover property (!$isunknown({ValidW, RegWriteW, ResValid, AmoWritePhase, AtomicDone}));

    // ── A extension ─────────────────────────────────────────────────────────────
    a_rmw_leaves_after_write: assert property ((IsRmwM && !StallW) |-> (AtomicDoneNowM || AtomicDone))
        else uvm_report_error("SVA_MEMORY", "AMO* left MEM without its cache write");
    a_rmw_leaves_after_write_cover: cover property ((IsRmwM && !StallW) |-> (AtomicDoneNowM || AtomicDone));
    a_rmw_read_then_write: assert property (RmwReadDoneM |=> AmoWritePhase && IsRmwM)
        else uvm_report_error("SVA_MEMORY", "AMO* read half not followed by its write half");
    a_rmw_read_then_write_cover: cover property (RmwReadDoneM |=> AmoWritePhase && IsRmwM);
    a_rmw_write_after_read: assert property ($rose(AmoWritePhase) |-> $past(RmwReadDoneM))
        else uvm_report_error("SVA_MEMORY", "AMO* write half without a read half");
    a_rmw_write_after_read_cover: cover property ($rose(AmoWritePhase) |-> $past(RmwReadDoneM));
    a_rmw_no_read_in_write: assert property ((IsRmwM && AmoWritePhase) |-> !CacheReadEnM)
        else uvm_report_error("SVA_MEMORY", "AMO* write half also reads the cache");
    a_rmw_no_read_in_write_cover: cover property ((IsRmwM && AmoWritePhase) |-> !CacheReadEnM);
    a_done_no_access: assert property (AtomicDone |-> !(CacheReadEnM || CacheWriteEnM))
        else uvm_report_error("SVA_MEMORY", "SC / AMO* touched the cache again after it was done");
    a_done_no_access_cover: cover property (AtomicDone |-> !(CacheReadEnM || CacheWriteEnM));
    a_done_only_frozen: assert property (AtomicDoneNowM && !StallW |=> !AtomicDone)
        else uvm_report_error("SVA_MEMORY", "AtomicDone set although MEM/WB advanced");
    a_done_only_frozen_cover: cover property (AtomicDoneNowM && !StallW |=> !AtomicDone);
    a_sc_needs_reservation: assert property ((IsScM && CacheWriteEnM) |-> (ResValid && (ResAddr == PAddrM)))
        else uvm_report_error("SVA_MEMORY", "SC writes without a matching reservation");
    a_sc_needs_reservation_cover: cover property ((IsScM && CacheWriteEnM) |-> (ResValid && (ResAddr == PAddrM)));
    a_sc_clears_reservation: assert property ((IsScM && AtomicDoneNowM) |=> !ResValid)
        else uvm_report_error("SVA_MEMORY", "SC did not clear the reservation");
    a_sc_clears_reservation_cover: cover property ((IsScM && AtomicDoneNowM) |=> !ResValid);
    a_lr_sets_reservation: assert property ((IsLrM && CacheHitC) |=> (ResValid && (ResAddr == $past(PAddrM))))
        else uvm_report_error("SVA_MEMORY", "LR did not register its reservation");
    a_lr_sets_reservation_cover: cover property ((IsLrM && CacheHitC) |=> (ResValid && (ResAddr == $past(PAddrM))));
    a_res_only_lr: assert property ($rose(ResValid) |-> $past(IsLrM && CacheHitC))
        else uvm_report_error("SVA_MEMORY", "reservation set by something other than LR");
    a_res_only_lr_cover: cover property ($rose(ResValid) |-> $past(IsLrM && CacheHitC));

    // ── Translation: DTLB miss, walker port ownership ───────────────────────────────────
    a_no_access_on_miss: assert property (DTLBMissM |-> !CacheReadEnM && !CacheWriteEnM)
        else uvm_report_error("SVA_MEMORY", "cache access during a DTLB miss");
    a_no_access_on_miss_cover: cover property (DTLBMissM && !CacheReadEnM && !CacheWriteEnM);
    a_ptw_owns_port: assert property (PTWBusy |-> !DCache.CPUWriteEn && (DCache.CPUReadEn == PtwReadEn) &&
                                                (DCache.CPUAddr == PtwAddr[FINAL_ADDR_WIDTH-1:0]))
        else uvm_report_error("SVA_MEMORY", "D-cache port carries more than the walker while PTWBusy");
    a_ptw_owns_port_cover: cover property (PTWBusy && PtwReadEn && DCache.CacheHit);
    a_walk_ends: assert property ($rose(PTWBusy) |-> ##[1:1000] !PTWBusy)
        else uvm_report_error("SVA_MEMORY", "walk did not end within 1000 cycles");
    c_d_walk: cover property ($rose(PTWBusy) && DTLBMissM);
    c_i_walk: cover property ($rose(PTWBusy) && ITLBMissF && !DTLBMissM);
    c_itlb_wait: cover property (ITLBWaitF);
    c_pte_access_fault: cover property (PTWBusy && PtwAddrFault);
    c_i_refill: cover property (RefillI);
    c_i_fault_page: cover property ($rose(FaultI) && !FaultAccI);
    c_i_fault_access: cover property ($rose(FaultI) && FaultAccI);
    // PTE read: 4 B on RV32, 8 B on RV64, naturally aligned, and checked as an S-mode load of that size
    a_pte_size: assert property (PTWBusy |-> DataPmp.ExtraGrains == 2'(FINAL_DATA_WIDTH == 64))
        else uvm_report_error("SVA_MEMORY", "PTE read PMP check is not the PTE size (8 B on RV64)");
    a_pte_size_cover: cover property (PTWBusy && DataPmp.ExtraGrains == 2'(FINAL_DATA_WIDTH == 64));
    a_pte_aligned: assert property (PtwReadEn |-> PtwAddr[MMU_PTE_OFF_W-1:0] == '0)
        else uvm_report_error("SVA_MEMORY", "PTE address not aligned to the PTE size");
    a_pte_aligned_cover: cover property (PtwReadEn && PtwAddr[MMU_PTE_OFF_W-1:0] == '0);
    // Non-canonical address (Priv §12.4): a page fault with priority, and never a walk
    a_vafault_no_walk: assert property (MemAccM && TranslateM && DTLBVAFault |-> !DTLBMissM)
        else uvm_report_error("SVA_MEMORY", "walk requested for a non-canonical address");
    a_vafault_no_walk_cover: cover property (MemAccM && TranslateM && DTLBVAFault && !DTLBMissM);
    a_vafault_page: assert property (MemAccM && TranslateM && DTLBVAFault |-> DataPageM && DataExcM)
        else uvm_report_error("SVA_MEMORY", "non-canonical address is not a data page fault");
    a_vafault_page_cover: cover property (MemAccM && TranslateM && DTLBVAFault && DataPageM && DataExcM);
    a_vafault_mode: assert property (DTLBVAFault |-> SatpMode != Bare)
        else uvm_report_error("SVA_MEMORY", "VAFault in Bare mode");
    a_vafault_mode_cover: cover property (DTLBVAFault && SatpMode != Bare);     // never fires on RV32
    c_vafault_load: cover property (MemAccM && TranslateM && DTLBVAFault && !MemWriteM);
    c_vafault_store: cover property (MemAccM && TranslateM && DTLBVAFault && MemWriteM);
    c_data_page_load: cover property (DataPageM && !MemWriteM);
    c_data_page_store: cover property (DataPageM && MemWriteM);

    // ── amo_unit / atomic results ───────────────────────────────────────────────
    a_amo_value: assert property ((IsRmwM && AmoWritePhase) |->
                                  (IsWordM ? (AmoNewM[31:0] == amo_w(AmoOpM, AtomicResult[31:0], WriteDataM[31:0]))
                                           : (AmoNewM == amo_x(AmoOpM, AtomicResult, WriteDataM))))
        else uvm_report_error("SVA_MEMORY", "amo_unit write value does not match op(old, rs2)");
    a_amo_value_cover: cover property ((IsRmwM && AmoWritePhase) |->
                                  (IsWordM ? (AmoNewM[31:0] == amo_w(AmoOpM, AtomicResult[31:0], WriteDataM[31:0]))
                                           : (AmoNewM == amo_x(AmoOpM, AtomicResult, WriteDataM))));
    a_amo_rd_old: assert property ((IsRmwM && AmoWritePhase) |-> ResultDataM == AtomicResult)
        else uvm_report_error("SVA_MEMORY", "AMO* rd is not the old memory value");
    a_amo_rd_old_cover: cover property ((IsRmwM && AmoWritePhase) |-> ResultDataM == AtomicResult);
    a_sc_result: assert property ((IsScM && !AtomicDone) |-> ResultDataM == XLEN'(!ScOkM))
        else uvm_report_error("SVA_MEMORY", "SC rd is not 0 on success / 1 on failure");
    a_sc_result_cover: cover property ((IsScM && !AtomicDone) |-> ResultDataM == XLEN'(!ScOkM));
    a_sc_fail_no_write: assert property ((IsScM && !ScOkM) |-> !CacheWriteEnM)
        else uvm_report_error("SVA_MEMORY", "failed SC wrote the cache");
    a_sc_fail_no_write_cover: cover property ((IsScM && !ScOkM) |-> !CacheWriteEnM);

    // Scenario covers: every AMO* op completes, SC succeeds and fails
    localparam amo_op_t RMW_OPS [9] = '{AMO_SWAP, AMO_ADD, AMO_XOR, AMO_AND, AMO_OR,
                                         AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU};
    for (genvar i = 0; i < 9; i++) begin : g_amo_op
        c_amo_op_done: cover property (IsRmwM && AtomicDoneNowM && AmoOpM == RMW_OPS[i]);
    end
    c_sc_success: cover property (IsScM && AtomicDoneNowM && ScOkM);
    c_sc_fail: cover property (IsScM && AtomicDoneNowM && !ScOkM);
    c_atomic_frozen: cover property (AtomicDoneNowM && StallW ##1 AtomicDone);

    // ── Uncached (I/O) path ───────────────────────────────────────────────────────
    localparam int BYTE_OFF_W = $clog2(XLEN / 8);
    logic [1:0] ArCnt, AwCnt, WCnt;                         // handshakes of the current uncached access
    logic [BYTE_OFF_W-1:0] UcOff;
    logic [XLEN-1:0] UcMask;                                // bits of the accessed bytes (spec: funct3[1:0] = log2 size)
    logic [XLEN/8-1:0] UcStrb;                              // their byte enables
    assign UcOff  = PAddrM[BYTE_OFF_W-1:0];
    assign UcMask = (funct3M[1:0] == 2'd3) ? '1 : ((XLEN'(1) << (8 << funct3M[1:0])) - XLEN'(1));
    assign UcStrb = ((funct3M[1:0] == 2'd3) ? {(XLEN/8){1'b1}} : ((XLEN/8)'(1) << (1 << funct3M[1:0])) - (XLEN/8)'(1)) << UcOff;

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

    a_uc_no_cache: assert property (UncachedM |-> !DCache.CPUReadEn && !DCache.CPUWriteEn)
        else uvm_report_error("SVA_MEMORY", "uncached access reached the cache CPU port");
    a_uc_no_cache_cover: cover property (UncachedM && !DCache.CPUReadEn && !DCache.CPUWriteEn);
    a_uc_one_beat: assert property (UcDone |-> MemWriteM ? (AwCnt == 2'd1 && WCnt == 2'd1 && ArCnt == 2'd0)
                                                         : (ArCnt == 2'd1 && AwCnt == 2'd0 && WCnt == 2'd0))
        else uvm_report_error("SVA_MEMORY", "uncached access is not exactly one AR or one AW + W");
    a_uc_one_beat_cover: cover property (UcDone && (MemWriteM ? (AwCnt == 2'd1 && WCnt == 2'd1 && ArCnt == 2'd0)
                                                              : (ArCnt == 2'd1 && AwCnt == 2'd0 && WCnt == 2'd0)));
    a_uc_no_second: assert property (UcBusy |-> ArCnt < 2'd2 && AwCnt < 2'd2 && WCnt < 2'd2)
        else uvm_report_error("SVA_MEMORY", "uncached access issued a second beat");
    a_uc_no_second_cover: cover property (UcBusy && ArCnt < 2'd2 && AwCnt < 2'd2 && WCnt < 2'd2);
    a_uc_len: assert property (UcBusy && (MARValid || MAWValid) |-> (MARValid ? MARLen == 8'd0 : MAWLen == 8'd0))
        else uvm_report_error("SVA_MEMORY", "uncached AxLEN is not 0");
    a_uc_len_ar_cover: cover property (UcBusy && MARValid && MARLen == 8'd0);
    a_uc_len_aw_cover: cover property (UcBusy && MAWValid && MAWLen == 8'd0);
    a_uc_read_addr: assert property (UcBusy && MARValid |-> MARAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                                            MARSize == CACHE_AXI_SIZE'(funct3M[1:0]))
        else uvm_report_error("SVA_MEMORY", "uncached AR is not the exact address / access size");
    a_uc_read_addr_cover: cover property (UcBusy && MARValid && MARAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                          MARSize == CACHE_AXI_SIZE'(funct3M[1:0]));
    a_uc_write_addr: assert property (UcBusy && MAWValid |-> MAWAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                                             MAWSize == CACHE_AXI_SIZE'(funct3M[1:0]))
        else uvm_report_error("SVA_MEMORY", "uncached AW is not the exact address / access size");
    a_uc_write_addr_cover: cover property (UcBusy && MAWValid && MAWAddr == PAddrM[FINAL_ADDR_WIDTH-1:0] &&
                                           MAWSize == CACHE_AXI_SIZE'(funct3M[1:0]));
    a_uc_write_data: assert property (UcBusy && MWValid |-> MWStrb == UcStrb && MWLast &&
                                      ((MWData >> (8 * UcOff)) & UcMask) == (WriteDataM & UcMask))
        else uvm_report_error("SVA_MEMORY", "uncached W is not the byte enables / store data");
    a_uc_write_data_cover: cover property (UcBusy && MWValid && MWStrb == UcStrb && MWLast &&
                                           ((MWData >> (8 * UcOff)) & UcMask) == (WriteDataM & UcMask));
    a_uc_cache_idle: assert property (UcBusy |-> DCache.state == AXI_IDLE)
        else uvm_report_error("SVA_MEMORY", "cache not AXI_IDLE while the uncached port owns the bus");
    a_uc_cache_idle_cover: cover property (UcBusy && DCache.state == AXI_IDLE);
    a_uc_done_held: assert property (UcDone && StallW |=> UcDone)
        else uvm_report_error("SVA_MEMORY", "uncached Done dropped while MEM is frozen");
    a_uc_done_held_cover: cover property (UcDone && StallW ##1 UcDone);
    a_uc_done_release: assert property (UcDone && !StallW |=> !UcBusy)
        else uvm_report_error("SVA_MEMORY", "uncached port busy after MEM advanced");
    a_uc_done_release_cover: cover property (UcDone && !StallW ##1 !UcBusy);
    c_uc_load: cover property (UcDone && MemReadM);
    c_uc_store: cover property (UcDone && MemWriteM);
    c_uc_freeze: cover property (UcDone && StallW ##1 UcDone && !StallW);

    // ── Misaligned loads and stores (Unpriv §2.6) ─────────────────────────────────
    // Geometry from the address and funct3[1:0] (access size 1 << funct3[1:0]), not from the pipeline
    localparam int DATA_BYTES = XLEN / 8;
    logic [3:0] SizeBytes;                                  // access size in bytes
    logic CrossWord;                                        // the access needs two cache words
    logic Misaligned;                                       // not naturally aligned
    logic [XLEN-1:0] HiWordVAddr;                           // first byte of the next word
    always_comb
    begin
        SizeBytes   = 4'd1 << funct3M[1:0];
        CrossWord   = MemAccM && !AmoM && ((5'(ALUOutM[BYTE_OFF_W-1:0]) + 5'(SizeBytes)) > 5'(DATA_BYTES));
        Misaligned  = (ALUOutM[2:0] & 3'(SizeBytes - 4'd1)) != 3'd0;
        HiWordVAddr = {ALUOutM[XLEN-1:BYTE_OFF_W] + 1'b1, BYTE_OFF_W'(0)};
    end

    // A crossing store writes nothing in its low-part check: the high part must pass first
    a_mis_no_early_write: assert property ((CrossWord && MemWriteM && MisState == MisLo) |-> !DCache.CPUWriteEn)
        else uvm_report_error("SVA_MEMORY", "crossing store wrote the cache before its high part was checked");
    a_mis_no_early_write_cover: cover property (CrossWord && MemWriteM && MisState == MisLo && AccessOkM && !DCache.CPUWriteEn);

    // Parts in order (low, high, store low-part write) and the access leaves MEM only from its last part:
    // 2 cache reads for a crossing load, a check and 2 cache writes for a crossing store
    a_mis_access_count: assert property ((CrossWord && !DataExcM && !StallW) |->
                                         ((MemWriteM && MisState == MisLoWr) || (!MemWriteM && MisState == MisHi)))
        else uvm_report_error("SVA_MEMORY", "crossing access left MEM before all its parts ran");
    a_mis_access_count_cover: cover property (CrossWord && !DataExcM && !StallW &&
                                              ((MemWriteM && MisState == MisLoWr) || (!MemWriteM && MisState == MisHi)));
    c_mis_load_done: cover property (CrossWord && !DataExcM && !StallW && !MemWriteM && MisState == MisHi);
    c_mis_store_done: cover property (CrossWord && !DataExcM && !StallW && MemWriteM && MisState == MisLoWr);
    a_mis_order_hi: assert property (MisState == MisHi |-> $past(MisState) != MisLoWr)
        else uvm_report_error("SVA_MEMORY", "high part ran after the store low-part write");
    a_mis_order_hi_cover: cover property (MisState == MisHi && $past(MisState) == MisLo);
    a_mis_order_lowr: assert property (MisState == MisLoWr |-> $past(MisState) != MisLo)
        else uvm_report_error("SVA_MEMORY", "store low-part write ran before the high part");
    a_mis_order_lowr_cover: cover property (MisState == MisLoWr && $past(MisState) == MisHi);

    // The uncached port (and its AXI address) never sees a misaligned access: it faults instead
    a_mis_not_io: assert property ((MemAccM && UncachedM) |-> !Misaligned)
        else uvm_report_error("SVA_MEMORY", "misaligned access reached the uncached port");
    a_mis_not_io_cover: cover property (MemAccM && UncachedM && !Misaligned);
    a_mis_not_io_axi: assert property ((MemAccM && UcBusy && (MARValid || MAWValid)) |-> !Misaligned)
        else uvm_report_error("SVA_MEMORY", "misaligned access issued on the uncached AXI port");
    a_mis_not_io_axi_cover: cover property (MemAccM && UcBusy && (MARValid || MAWValid) && !Misaligned);

    // A fault on the high part reports its first byte (the next word); on the low part, the access address
    a_mis_tval: assert property ((CrossWord && DataExcM && MisState == MisHi) |-> DataTvalM == HiWordVAddr)
        else uvm_report_error("SVA_MEMORY", "high-part fault does not report the first byte of the next word");
    a_mis_tval_cover: cover property (CrossWord && DataExcM && MisState == MisHi && DataTvalM == HiWordVAddr);
    a_mis_tval_lo: assert property ((DataExcM && MisState != MisHi) |-> DataTvalM == ALUOutM)
        else uvm_report_error("SVA_MEMORY", "low-part fault does not report the access address");
    a_mis_tval_lo_cover: cover property (DataExcM && MisState != MisHi && DataTvalM == ALUOutM);

    // ── FLW (Unpriv §20.5): the loaded word, not the FPU result, becomes the FPR value in W ──
    a_flw_word: assert property (!StallW && !FlushW && FpLoadM |=> FPUOutW == FINAL_FLP_WIDTH'($past(ResultDataM)))
        else uvm_report_error("SVA_MEMORY", "FLW did not write the loaded word into FPUOutW");
    a_flw_word_cover: cover property (!StallW && !FlushW && FpLoadM ##1 FPUOutW == FINAL_FLP_WIDTH'($past(ResultDataM)));
endmodule

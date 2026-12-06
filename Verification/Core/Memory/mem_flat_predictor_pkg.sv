// =============================================================================
// mem_flat_predictor_pkg.sv
// -----------------------------------------------------------------------------
// ARCHITECTURAL (flat) reference model for the Memory stage.
//
// Philosophy (how ARM/AMD/Intel actually check a cache):
//   A cache is *transparent* - a correct cache returns the same load DATA as a
//   system with no cache at all. So the golden model is NOT a structural twin
//   of the RTL cache (ways / LRU / fill timing). It is a flat, address-keyed
//   memory with correct read-after-write semantics. Replacement policy, victim
//   selection and fill latency are PERFORMANCE features, not architectural
//   correctness, so they are deliberately absent here and are checked instead
//   by white-box SVA bound into cache.sv (see cache_sva.sv).
//
// What this models:
//   - Loads and stores from the ISA: SB/SH/SW(/SD) write only their bytes,
//     LB/LH/LW(/LD) sign-extend and LBU/LHU(/LWU) zero-extend the addressed
//     bytes of the last values written. ReadDataW is compared for loads only.
//   - Misaligned loads and stores (Unpriv §2.6, Zicclsm): in cacheable memory they succeed, byte-exact, however
//     they straddle a word, a cache line or a page; the access is checked in two parts, as the spec's per-page split
//     of an access (Priv §3.7.1.3 PMP over the bytes of each part, Priv §12.3.2 translation of each page): the low
//     part is the bytes up to the end of the page (the whole access when it stays in one page), the high part the
//     bytes beyond the low word, which lie in the next page only when the access crosses one. Nothing is written
//     unless both parts pass. A fault reports its part's address in tval (Priv §3.1.16): the access address for the
//     low part, the first byte of the next word for the high part. A misaligned access to I/O has side effects
//     and is never emulated: access fault (Unpriv §2.6). Which part is in MEM this cycle (MisPart, the pipeline's
//     part sequencer, which depends on cache timing the flat model has no view of) selects the part whose fault
//     DataExcM shows; the architectural effect and the fault of the whole access never depend on it, and an access that leaves
//     MEM without a fault must leave from its last part (a load: high, a store: low-part write).
//   - FLW (FpLoadM) writes the low word of the loaded value into FPUOutW (Unpriv §20.5);
//     it is compared only when the load itself is defined.
//   - All other *W outputs are plain MEM/WB pipeline-register passthroughs of
//     the *M inputs, shadowed with emit-before-update exactly like the DUT.
//   - StallW (any cache miss freezes the pipeline) holds MEM/WB, and the
//     access commits in the cycle MEM advances.
//   - A extension, from Zalrsc/Zaamo: LR loads and registers a reservation;
//     SC stores rs2 and returns 0 iff the reservation is valid for exactly
//     its address (else 1, no store), and always clears it; AMO* return the
//     old value and store f(old, rs2). Each commits once, when MEM advances,
//     however long the DUT holds it in MEM.
//   - Translation, from Priv §12.3.2 over mem_ref: on RV64 a
//     non-canonical VA (bits 63:va_bits-1 not all equal, §12.4) is a page fault with
//     priority over everything else, no walk; else the walk (vm_levels(mode) levels,
//     PTE reads are S-mode loads of the PTE size, 4 B / 8 B, PMP- and RAM-checked),
//     vm_ref_pkg::pte_eval / pte_check on the leaf, a superpage keeps the low VPN
//     bits, then PMP/RAM of the PA; loads, stores and the reservation use the PA.
//     Page tables never change (mem_test), so a TLB hit equals this walk whatever
//     its ASID / G tag, flush or page level, and the DTLB needs no model. While PTWBusy no fault is visible yet (the walk decides it).
//   - Walker I side: a refill or a new held fault must answer the ITLB miss
//     (ITLBMissF, VAddrI) with this walk's raw leaf (VPN, PPN, level, {G, D, A, U, X, W, R}, the walk's ASID) or fault kind; a held fault
//     stays until FaultClearI; ITLBWaitF = ITLBMissF && MEM holds a memory
//     instruction or FENCE.I.
//
// Reset (the one place a flat model needs help):
//   A write-back cache can hold a dirty line whose store has NOT yet reached
//   data_memory. An async reset drops that line WITHOUT a write-back, so the
//   store is lost in the DUT. The flat model cannot know which stores were
//   flushed, so on reset it RESYNCS mem_ref from the real data_memory contents
//   via a UVM HDL backdoor (uvm_hdl_read) - the professional "scoreboard
//   realign on reset". After resync both sides start from the same image.
//
// Drop-in: same ports/emit contract as mem_predictor. To use, swap the env's
//   `mem_predictor` for `mem_flat_predictor` (see integration notes at bottom).
// =============================================================================
package mem_flat_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import riscv_iss_pkg::riscv_iss;
    import vm_ref_pkg::*;
    import mem_item_pkg::*;

    typedef enum {WALK_LEAF, WALK_PAGE, WALK_ACCESS} walk_t;

    // Result of checking one part of an access: fault, page fault (else access fault), physical address of its first byte
    typedef struct
    {
        bit          exc;
        bit          page;
        logic [63:0] pa;
    } part_t;

    class mem_flat_predictor extends base_predictor #(mem_item);

        `uvm_component_utils(mem_flat_predictor)

        riscv_iss pmp_ref = new();

        function new (string name = "mem_flat_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        mem_item exp, exp_clone, shadow_inputs;

        localparam int DATA_BYTES = FINAL_DATA_WIDTH / 8;
        localparam int PTE_BYTES  = FINAL_DATA_WIDTH / 8;              // 4 B on RV32, 8 B on RV64
        localparam int BYTE_OFF_W = $clog2(DATA_BYTES);
        localparam int DEPTH      = 2**(FINAL_ADDR_WIDTH - BYTE_OFF_W);
        typedef logic [FINAL_DATA_WIDTH-1:0] x_t;

        // Hierarchical path to the data_memory array for backdoor resync on
        // reset. Parameterised so it can be retargeted via config_db if the TB
        // instance names change.
        string bkdr_path = "mem_top.DataMem.mem";

        // Flat architectural memory image (one entry per XLEN word).
        logic signed [FINAL_DATA_WIDTH-1:0] mem_ref [DEPTH];

        // Track rst to resync once per reset pulse (on the falling edge), not
        // every reset cycle - data_memory is stable for the whole reset.
        logic prev_rst = 1'b1;

        // LR/SC reservation on the PA (cleared by reset, like the DUT)
        bit                          res_valid;
        logic [63:0]                 res_addr;

        // Walker I side: fault held last cycle, and whether last cycle's ITLB miss walks to a fault
        bit                          q_FaultI, q_FaultAccI, q_ifault, q_iacc;

        // ── MEM/WB pipeline-register shadows (emit-before-update) ────────────
        logic                               q_ValidW;
        logic                               q_LoadW;
        logic signed [FINAL_DATA_WIDTH-1:0] q_ReadDataW;
        gpr_t                               q_RdW;
        logic                               q_RegWriteW;
        selector_t                          q_SelectorW;
        logic [FINAL_DATA_WIDTH-1:0]        q_PCPlus4W;
        logic [FINAL_DATA_WIDTH-1:0]        q_CsrOutW;
        logic signed [FINAL_DATA_WIDTH-1:0] q_ALUOutW;
        fpr_t                               q_RdFW;
        logic [FINAL_FLP_WIDTH-1:0]         q_FPUOutW;
        move_operation_t                    q_MoveOperationW;
        logic                               q_FPURegWriteW;
logic                               q_FpLoadW;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp      = mem_item::type_id::create("exp");
            void'(uvm_config_db #(string)::get(this,"","BKDR_PATH",bkdr_path));
            reset_shadow();
        endfunction:build_phase

        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            res_valid = 1'b0;
            reset_shadow();
            foreach(mem_ref[i])
                mem_ref[i] = '0;
        endtask:reset_phase

        // Mirror the memory_stage MEM/WB reset block (output defaults only).
        function void reset_shadow ();
            q_ValidW         = 1'b0;
            q_LoadW          = 1'b0;
            q_RdW            = zero;
            q_RegWriteW      = 1'b0;
            q_SelectorW      = ALUToReg;
            q_ALUOutW        = '0;
            q_ReadDataW      = '0;
            q_PCPlus4W       = '0;
            q_CsrOutW        = '0;
            q_RdFW           = f0;
            q_FPUOutW        = '0;
            q_MoveOperationW = FPUToFPU;
            q_FPURegWriteW   = 1'b0;
            q_FpLoadW        = 1'b0;
        endfunction:reset_shadow

        // Backdoor realign: rebuild the flat image from the DUT's data_memory,
        // the post-reset source of truth (dirty cache lines were dropped). Uses
        // the UVM HDL backdoor; requires +acc on the data_memory array.
        function void resync_from_memory ();
            logic [FINAL_DATA_WIDTH-1:0] word;
            for(int i = 0; i < DEPTH; i++)
            begin
                if(uvm_hdl_read($sformatf("%s[%0d]", bkdr_path, i), word))
                    mem_ref[i] = word;
            end
        endfunction:resync_from_memory

        // PMA: the top 4 KiB of RAM is I/O (mem_top PMA_MAP): uncached, no AMO / LR / SC, no PTEs (Priv §3.6)
        function automatic bit in_io (logic [63:0] pa);
            return mem_item::dut_has_io && (pa >= IO_BASE) && (pa < IO_LIMIT);
        endfunction:in_io

        // Priv §12.4: VA[63:va_bits-1] must all equal bit va_bits-1; only RV64 can break it
        function automatic bit non_canonical (mem_item t, logic [63:0] va);
            int top;
            if (FINAL_DATA_WIDTH == 32 || t.SatpMode == Bare)
                return 0;
            top = vm_va_bits(t.SatpMode) - 1;
            for (int b = top + 1; b < FINAL_DATA_WIDTH; b++)
                if (va[b] != va[top])
                    return 1;
            return 0;
        endfunction:non_canonical

        // Walk of va over mem_ref (Priv §12.3.2 steps 2-5, vm_levels(mode) levels, PTE size 4 / 8 B):
        // the raw leaf PTE and its level, or the fault kind. A PTE read is an S-mode load of the PTE
        // size, PMP- and RAM-checked.
        function automatic walk_t walk (mem_item t, logic [63:0] va, output logic [63:0] pte, output int leaf_level);
            logic [MMU_PA_W-1:0]  a;
            logic [MMU_PPN_W-1:0] base;
            logic [MMU_IDX_W-1:0] seg;
            base = t.SatpPpn;
            pte  = '0;
            leaf_level = 0;
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            for(int level = vm_levels(t.SatpMode) - 1; level >= 0; level--)
            begin
                seg = MMU_IDX_W'(va >> (12 + level * MMU_IDX_W));
                a = {base, seg, MMU_PTE_OFF_W'(0)};
                if(((a >> FINAL_ADDR_WIDTH) != 0) || in_io(a) || !pmp_ref.pmp_ok(PMP_PA_W'(a), PTE_BYTES, 0, SupervisorMode))
                    return WALK_ACCESS;
                pte  = 64'(x_t'(mem_ref[a >> BYTE_OFF_W]) >> (8 * (a % DATA_BYTES)));
                if (PTE_BYTES == 4)
                    pte = pte & 64'hFFFF_FFFF;
                leaf_level = level;
                case(pte_eval(pte, level))
                    PTE_POINTER: base = pte[MMU_PPN_W+9:10];
                    PTE_LEAF:    return WALK_LEAF;
                    default:     return WALK_PAGE;
                endcase
            end
            return WALK_PAGE;
        endfunction:walk

        // A load / store in MEM that can touch memory
        function automatic bit mem_access (mem_item t);
            return t.ValidM && (t.MemReadM || t.MemWriteM) && !t.TrapPendingM;
        endfunction:mem_access

        // Check of one part of the M access: nbytes bytes from va. Canonical VA, walk, leaf check, then PMP/RAM
        // of the PA; page fault beats access fault. Misaligned or atomic accesses to I/O fault (Unpriv §2.6, Priv §3.6.3).
        function automatic part_t check_part (mem_item t, logic [63:0] va, int nbytes);
            part_t       r;
            logic [63:0] pte;
            int          level;
            walk_t       k;
            logic [MMU_PPN_W-1:0] ppn;
            r.exc  = 0;
            r.page = 0;
            r.pa   = va;
            if((t.SatpMode != Bare) && (t.DataMode != MachineMode))
            begin
                if(non_canonical(t, va))
                begin
                    r.exc  = 1;
                    r.page = 1;
                    return r;
                end
                k = walk(t, va, pte, level);
                if(k == WALK_ACCESS)
                begin
                    r.exc = 1;
                    return r;
                end
                r.page = (k == WALK_PAGE) ||
                         pte_check({pte[7], pte[6], pte[4], pte[3], pte[2], pte[1]}, 0, t.MemWriteM,
                                   t.DataMode, t.MStatusSUM, t.MStatusMXR);
                if(r.page)
                begin
                    r.exc = 1;
                    return r;
                end
                ppn = pte[MMU_PPN_W+9:10];
                for(int b = 0; b < level * MMU_IDX_W; b++)
                    ppn[b] = va[12 + b];
                r.pa = {ppn, va[11:0]};
            end
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            r.exc = ((r.pa >> FINAL_ADDR_WIDTH) != 0) ||
                    (in_io(r.pa) && (t.AmoM || ((t.ALUOutM % (1 << t.funct3M[1:0])) != 0))) ||
                    !pmp_ref.pmp_ok(PMP_PA_W'(r.pa), nbytes, int'(t.MemWriteM), t.DataMode);
            return r;
        endfunction:check_part

        // Both parts of the M access (hi is meaningful only when cross_word). The low part runs to the end of the page
        // (the whole access when it stays in one page); the high part is the bytes beyond the low word.
        function automatic void access_parts (mem_item t, output part_t lo, output part_t hi, output bit cross_word,
                                              output bit cross_page, output logic [63:0] hi_va, output int lo_bytes);
            logic [63:0] va;
            int          size, word_off, page_off;
            va         = $unsigned(t.ALUOutM);
            lo         = '{exc: 0, page: 0, pa: va};
            hi         = '{exc: 0, page: 0, pa: 64'(0)};
            hi_va      = va;
            lo_bytes   = 0;
            cross_word = 0;
            cross_page = 0;
            if(!mem_access(t))
                return;
            size       = 1 << t.funct3M[1:0];
            word_off   = int'(va % DATA_BYTES);
            page_off   = int'(va % 4096);
            cross_word = !t.AmoM && (word_off + size > DATA_BYTES);
            cross_page = cross_word && (page_off + size > 4096);
            hi_va      = 64'(x_t'(va + 64'(DATA_BYTES - word_off)));         // first byte of the next word, wraps at XLEN
            if(cross_page)
                lo_bytes = 4096 - page_off;
            else
                lo_bytes = size;
            lo = check_part(t, va, lo_bytes);
            if(cross_word)
                hi = check_part(t, hi_va, size - (DATA_BYTES - word_off));
        endfunction:access_parts

        // Fault, kind and tval shown by the part in MEM this cycle (the walker decides while PTWBusy: nothing yet)
        function automatic bit data_exc (mem_item t, part_t lo, part_t hi, bit cross_word, logic [63:0] hi_va,
                                         output bit page, output logic [63:0] tval);
            page = 0;
            tval = $unsigned(t.ALUOutM);
            if(!mem_access(t) || t.PTWBusy)
                return 0;
            if(cross_word && (t.MisPart == MisHi))
            begin
                page = hi.page;
                tval = hi_va;
                return hi.exc;
            end
            page = lo.page;
            return lo.exc;
        endfunction:data_exc

        // Architectural load/store (ISA semantics). Called when MEM advances.
        function void flat_predict (mem_item t);
            part_t       lo, hi;
            bit          cross_word, cross_page, exc;
            logic [63:0] hi_va, bpa;
            int unsigned word_addr, lane;
            int          lo_bytes, size;
            x_t v;
            access_parts(t, lo, hi, cross_word, cross_page, hi_va, lo_bytes);
            exc       = lo.exc || (cross_word && hi.exc);
            size      = 1 << t.funct3M[1:0];
            q_LoadW   = t.MemReadM && !t.TrapPendingM && !exc;
            q_ReadDataW = '0;
            if(t.TrapPendingM || exc)
                return;
            if(t.AmoM)
            begin
                word_addr = lo.pa[FINAL_ADDR_WIDTH-1:0] >> BYTE_OFF_W;
                atomic_predict(t, lo.pa, word_addr, int'(lo.pa[FINAL_ADDR_WIDTH-1:0] % DATA_BYTES), size);
                return;
            end
            v = '0;
            for(int i = 0; i < size; i++)
            begin
                if(cross_page && (i >= lo_bytes))
                    bpa = hi.pa + 64'(i - lo_bytes);      // the next page
                else
                    bpa = lo.pa + 64'(i);
                word_addr = bpa[FINAL_ADDR_WIDTH-1:0] >> BYTE_OFF_W;
                lane      = bpa[FINAL_ADDR_WIDTH-1:0] % DATA_BYTES;
                if(t.MemWriteM)
                    mem_ref[word_addr][8*lane +: 8] = t.WriteDataM[8*i +: 8];
                if(t.MemReadM)
                    v[8*i +: 8] = mem_ref[word_addr][8*lane +: 8];
            end
            if(t.MemReadM)
            begin
                case(load_store_t'(t.funct3M))
                    B:       q_ReadDataW = x_t'(signed'(v[7:0]));
                    HW:      q_ReadDataW = x_t'(signed'(v[15:0]));
                    W:       q_ReadDataW = x_t'(signed'(v[31:0]));
                    BU:      q_ReadDataW = x_t'(v[7:0]);
                    HWU:     q_ReadDataW = x_t'(v[15:0]);
                    WU:      q_ReadDataW = x_t'(v[31:0]);
                    default: q_ReadDataW = v;                   // LD
                endcase
            end
        endfunction:flat_predict

        // LR / SC / AMO* (.W sign-extends the old value into rd)
        function void atomic_predict (mem_item t, logic [63:0] pa, int unsigned word_addr, int unsigned off, int unsigned size);
            x_t old, src, nv;
            bit ok;
            old = x_t'(mem_ref[word_addr]) >> (8*off);
            src = t.WriteDataM;
            if(size == 4)
            begin
                old = x_t'(signed'(old[31:0]));
                src = x_t'(signed'(src[31:0]));
            end
            q_LoadW = 1'b1;
            case(t.AmoOpM)
                AMO_LR: begin
                    q_ReadDataW = old;
                    res_valid = 1'b1;
                    res_addr = pa;
                    return;
                end
                AMO_SC: begin
                    ok = res_valid && (res_addr == pa);
                    q_ReadDataW = ok ? '0 : x_t'(1);
                    res_valid = 1'b0;
                    if(!ok)
                        return;
                    nv = src;
                end
                AMO_SWAP: nv = src;
                AMO_ADD:  nv = old + src;
                AMO_XOR:  nv = old ^ src;
                AMO_AND:  nv = old & src;
                AMO_OR:   nv = old | src;
                AMO_MIN:  nv = ($signed(old) < $signed(src)) ? old : src;
                AMO_MAX:  nv = ($signed(old) > $signed(src)) ? old : src;
                AMO_MINU: nv = (size == 4) ? ((old[31:0] < src[31:0]) ? old : src) : ((old < src) ? old : src);
                default:  nv = (size == 4) ? ((old[31:0] > src[31:0]) ? old : src) : ((old > src) ? old : src);
            endcase
            if(t.AmoOpM != AMO_SC)
                q_ReadDataW = old;
            for(int i = 0; i < size; i++)
                mem_ref[word_addr][8*(off+i) +: 8] = nv[8*i +: 8];
        endfunction:atomic_predict

        // Compute the NEXT-cycle *W passthrough shadow from this cycle's *M
        // inputs (identical to the registered MEM/WB passthrough in the DUT).
        function void update_shadow (mem_item t);
            q_ValidW         = t.ValidM;
            q_RdW            = t.RdM;
            q_RegWriteW      = t.RegWriteM;
            q_SelectorW      = t.SelectorM;
            q_ALUOutW        = t.ALUOutM;
            q_CsrOutW        = t.CsrOutM;
            q_PCPlus4W       = t.PCPlus4M;
            q_RdFW           = t.RdFM;
            q_FpLoadW        = t.FpLoadM;
            if(t.FpLoadM)
                q_FPUOutW    = q_ReadDataW[FINAL_FLP_WIDTH-1:0];   // FLW: the low word of the load (Unpriv §20.5)
            else
                q_FPUOutW    = t.FPUOutM;
            q_MoveOperationW = t.MoveOperationM;
            q_FPURegWriteW   = t.FPURegWriteM;
        endfunction:update_shadow

        // ── Emit-before-update reference model ───────────────────────────────
        virtual function void write (mem_item t);
            bit          exc, page, cross_word, cross_page;
            logic [63:0] tval, hi_va;
            int          lo_bytes;
            part_t       lo, hi;
            logic [63:0] ipte;
            int          ilevel;
            walk_t       ik;
            // Async active-low rst clears the registered *W immediately and the
            // DUT cache loses any dirty lines; realign the flat image to the
            // data_memory ground truth in the SAME cycle.
            if(!t.rst)
            begin
                res_valid = 1'b0;
                reset_shadow();
                if(prev_rst)            // falling edge of rst only
                    resync_from_memory();
            end
            prev_rst = t.rst;

            // Emit the *W shadow built last cycle (= what the DUT registered at
            // the most recent posedge and the monitor sampled this cycle).
            exp.ValidW         = q_ValidW;
            access_parts(t, lo, hi, cross_word, cross_page, hi_va, lo_bytes);
            exc = data_exc(t, lo, hi, cross_word, hi_va, page, tval);
            exp.DataExcM       = exc;                    // combinational in the inputs, rst included
            exp.DataExcCauseM  = t.MemWriteM ? (page ? StorePageFault : StoreAccessFault)
                                             : (page ? LoadPageFault : LoadAccessFault);
            exp.DataTvalM      = tval[FINAL_DATA_WIDTH-1:0];
            // An access that crosses a word and leaves MEM without a fault ran every part: it leaves from the last one
            // (a load: the high word read; a store: the low-part write)
            exp.chk_part       = t.rst && !t.StallW && mem_access(t) && cross_word && !lo.exc && !hi.exc;
            if(t.MemWriteM)
                exp.LastPart   = MisLoWr;
            else
                exp.LastPart   = MisHi;

            // Walker I side (refill and fault are combinational / held in the DUT)
            ik = walk(t, $unsigned(t.VAddrI), ipte, ilevel);
            exp.ITLBWaitF      = t.ITLBMissF && t.ValidM && (t.MemReadM || t.MemWriteM || t.FenceIM);
            exp.RefillI        = t.RefillI && t.ITLBMissF && (ik == WALK_LEAF);
            exp.RefillVPN      = t.VAddrI[MMU_VPN_W+11:12];
            exp.RefillPPN      = ipte[MMU_PPN_W+9:10];
            exp.RefillLevel    = 3'(ilevel);
            exp.RefillFlags    = {ipte[5], ipte[7], ipte[6], ipte[4], ipte[3], ipte[2], ipte[1]};     // {G, D, A, U, X, W, R}
            exp.RefillAsid     = t.SatpAsid;                   // held for the whole walk (the driver keeps satp while StallW)
            exp.FaultI         = t.rst && (q_FaultI || (t.FaultI && q_ifault));
            exp.FaultAccI      = q_FaultI ? q_FaultAccI : q_iacc;
            q_FaultI           = t.rst && t.FaultI && !t.FaultClearI;
            q_FaultAccI        = t.FaultAccI;
            q_ifault           = t.rst && t.ITLBMissF && (ik != WALK_LEAF);
            q_iacc             = (ik == WALK_ACCESS);
            exp.chk_readdata   = q_LoadW;
            exp.ReadDataW      = q_ReadDataW;
            exp.RdW            = q_RdW;
            exp.RegWriteW      = q_RegWriteW;
            exp.SelectorW      = q_SelectorW;
            exp.PCPlus4W       = q_PCPlus4W;
            exp.CsrOutW        = q_CsrOutW;
            exp.ALUOutW        = q_ALUOutW;
            exp.RdFW           = q_RdFW;
            exp.FPUOutW        = q_FPUOutW;
            exp.chk_fpuout     = !q_FpLoadW || q_LoadW;
            exp.MoveOperationW = q_MoveOperationW;
            exp.FPURegWriteW   = q_FPURegWriteW;

            // Stamp the matching cycle's inputs for readable messaging.
            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            // Clone before publishing so the FIFO never holds the mutating exp.
            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            // Advance the model from this cycle's *M inputs when MEM advances.
            if(t.rst && !t.StallW)
            begin
                flat_predict(t);
                if(t.FlushW)
                begin
                    reset_shadow();
                    q_LoadW = 1'b1;       // Flushed ReadDataW must be zero.
                end
                else
                    update_shadow(t);
            end

            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone input item for shadow - check for non-cloneable fields")
        endfunction:write
    endclass:mem_flat_predictor
endpackage:mem_flat_predictor_pkg

// =============================================================================
// Notes
// -----------------------------------------------------------------------------
// - Backdoor path defaults to "mem_top.DataMem.mem"; risc_test sets
//   BKDR_PATH to "risc_top.DataMem.mem". Needs -voptargs=+acc.
// - The model is associativity- and fill-timing-agnostic: it passes for any
//   CACHE_WAY / CACHE_LINE_WORDS. LRU/victim/fill correctness is covered by
//   cache_sva.sv.
// =============================================================================

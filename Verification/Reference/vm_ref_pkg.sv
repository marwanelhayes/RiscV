// =============================================================================
// vm_ref_pkg.sv
// -----------------------------------------------------------------------------
// Page-based virtual-memory reference rules written from the Privileged spec
// (Priv §12.3.2 translation process, §12.4 Sv39 PTE format, Svade). Sv32 on
// RV32; Sv39 / Sv48 / Sv57 on RV64 (the PTE format is the same for all three,
// only the level count differs). pte_check (steps 6, 8, 9) is shared by the
// TLB predictor and the ISS, pte_eval (steps 3-5, 7) is one walk step.
// =============================================================================
package vm_ref_pkg;

    import shared_pkg::*;

    typedef enum {PTE_POINTER, PTE_LEAF, PTE_PAGE_FAULT} pte_kind_t;

    // One PTE read at a table level (0 = leaf table). An RV32 PTE is passed
    // zero-extended, so its bits 63:32 are 0.
    function automatic pte_kind_t pte_eval (logic [63:0] pte, int level);
        bit                   n, v, r, w, x, u, a, d;
        logic [1:0]           pbmt;
        logic [6:0]           reserved;
        logic [MMU_PPN_W-1:0] ppn;
        logic [MMU_PPN_W-1:0] low_ppn;
        {n, pbmt, reserved} = pte[63:54];
        {d, a, u, x, w, r, v} = {pte[7], pte[6], pte[4], pte[3], pte[2], pte[1], pte[0]};
        ppn = pte[MMU_PPN_W+9:10];
        low_ppn = MMU_PPN_W'((64'd1 << (level * MMU_IDX_W)) - 1);
        if (n || pbmt != 0 || reserved != 0)
            return PTE_PAGE_FAULT;   // step 3: bits 60:54 reserved, 62:61 without Svpbmt, 63 without Svnapot (Priv §12.4.1)
        if (!v || (!r && w))
            return PTE_PAGE_FAULT;   // step 3
        if (!r && !x)
        begin
            if (level == 0 || d || a || u)
                return PTE_PAGE_FAULT;   // step 4: no level left; non-leaf D/A/U reserved (spec leaves it open; Spike mmu.cc:769-772 faults)
            return PTE_POINTER;
        end
        if ((ppn & low_ppn) != 0)
            return PTE_PAGE_FAULT;   // step 7: misaligned superpage
        return PTE_LEAF;
    endfunction:pte_eval

    // flags = {D, A, U, X, W, R}; returns 1 when the access raises a page fault
    function automatic bit pte_check (logic [5:0] flags, bit is_fetch, bit is_store,
                                      priv_mode_t mode, bit sum, bit mxr);
        bit d, a, u, x, w, r;
        {d, a, u, x, w, r} = flags;
        if (mode == UserMode && !u)
            return 1;   // step 6: U-mode needs U=1
        if (mode != UserMode && u && (is_fetch || !sum))
            return 1;   // S-mode: never fetch from U, load/store only with SUM
        if (is_fetch  && !x)
            return 1;   // step 6: fetch needs X
        if (!is_fetch && is_store && !w)
            return 1;   // store needs W
        if (!is_fetch && !is_store && !(r || (mxr && x)))
            return 1;   // load needs R, or X with MXR
        if (!a)
            return 1;   // step 8: Svade, A = 0 faults
        if (is_store && !d)
            return 1;   // step 9: Svade, D = 0 faults on a store
        return 0;
    endfunction:pte_check

endpackage:vm_ref_pkg

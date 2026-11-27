// =============================================================================
// sv32_ref_pkg.sv
// -----------------------------------------------------------------------------
// Sv32 reference rules written from Priv §12.3.2 (Svade): pte_check (steps
// 6, 8, 9) is shared by the TLB predictor and the ISS, pte_eval (steps 3-5)
// is the ISS walk step.
// =============================================================================
package sv32_ref_pkg;

    import shared_pkg::*;

    typedef enum {PTE_POINTER, PTE_LEAF, PTE_PAGE_FAULT} pte_kind_t;

    // One PTE read at level (1 = root table, 0 = leaf table)
    function automatic pte_kind_t pte_eval (logic [31:0] pte, int level);
        bit d, a, u, x, w, r, v;
        {d, a, u, x, w, r, v} = {pte[7], pte[6], pte[4], pte[3], pte[2], pte[1], pte[0]};
        if (!v || (!r && w))
            return PTE_PAGE_FAULT;   // step 3 (Sv32 has no reserved PTE bits)
        if (!r && !x)
        begin
            if (level == 0 || d || a || u)
                return PTE_PAGE_FAULT;   // step 4: no level left; non-leaf D/A/U are reserved (Spike mmu.cc:769-772)
            return PTE_POINTER;
        end
        if (level == 1 && pte[19:10] != 0)
            return PTE_PAGE_FAULT;   // misaligned megapage (Spike mmu.cc:783)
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

endpackage:sv32_ref_pkg

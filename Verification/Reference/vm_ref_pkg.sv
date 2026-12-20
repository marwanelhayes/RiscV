// Used by riscv_iss_pkg, tlb_predictor_pkg, ptw_predictor_pkg, fetch_predictor_pkg and mem_flat_predictor_pkg via import.
package vm_ref_pkg;

    import shared_pkg::*;

    typedef enum {PTE_POINTER, PTE_LEAF, PTE_PAGE_FAULT} pte_kind_t;

    // Classifies one PTE read at a table level (0 = leaf table) as pointer, leaf or page fault.
    function automatic pte_kind_t pte_eval (logic [63:0] pte, int level);
        bit n, v, r, w, x, u, a, d;
        logic [1:0] pbmt;
        logic [6:0] reserved;
        logic [MMU_PPN_W-1:0] ppn;
        logic [MMU_PPN_W-1:0] low_ppn;
        {n, pbmt, reserved} = pte[63:54];
        {d, a, u, x, w, r, v} = {pte[7], pte[6], pte[4], pte[3], pte[2], pte[1], pte[0]};
        ppn = pte[MMU_PPN_W+9:10];
        low_ppn = MMU_PPN_W'((64'd1 << (level * MMU_IDX_W)) - 1);
        if (n || pbmt != 0 || reserved != 0)
            return PTE_PAGE_FAULT;
        if (!v || (!r && w))
            return PTE_PAGE_FAULT;
        if (!r && !x)
        begin
            if (level == 0 || d || a || u)
                return PTE_PAGE_FAULT;
            return PTE_POINTER;
        end
        if ((ppn & low_ppn) != 0)
            return PTE_PAGE_FAULT;
        return PTE_LEAF;
    endfunction:pte_eval

    // Returns 1 when an access with these PTE flags {D, A, U, X, W, R} raises a page fault.
    function automatic bit pte_check (logic [5:0] flags, bit is_fetch, bit is_store,
                                      priv_mode_t mode, bit sum, bit mxr);
        bit d, a, u, x, w, r;
        {d, a, u, x, w, r} = flags;
        if (mode == UserMode && !u)
            return 1;
        if (mode != UserMode && u && (is_fetch || !sum))
            return 1;
        if (is_fetch  && !x)
            return 1;
        if (!is_fetch && is_store && !w)
            return 1;
        if (!is_fetch && !is_store && !(r || (mxr && x)))
            return 1;
        if (!a)
            return 1;
        if (is_store && !d)
            return 1;
        return 0;
    endfunction:pte_check

endpackage:vm_ref_pkg

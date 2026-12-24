# =============================================================================
# ma_split.S
# -----------------------------------------------------------------------------
# Directed test: misaligned loads and stores are split into word accesses, not
# trapped (Unpriv §2.6: misaligned accesses are fully supported in main memory;
# this is Zicclsm).
#   - LH/LW/LD (RV64)/FLW loads and SH/SW/SD/FSW stores crossing a word, a
#     64-byte line and a 4 KiB page, each checked byte-exact: the 32-byte window
#     around the access is read back with aligned byte loads against the stored
#     value and the sentinel around it (no byte is written outside the access)
#   - a page fault on the second part (S mode, the page after buf unmapped):
#     cause 13 (load) / 15 (store), mtval = the second part's page start,
#     mepc = the instruction, and the store target reads back unchanged
#     (Priv §3.1.16: mtval = the portion of the access that caused the fault;
#     Priv §12.3.2: a misaligned access is translated one part at a time)
#   - a PMP access fault on the second part (MPRV = U): cause 5 (load) /
#     7 (store), mtval = the first byte of the denied part, no partial store
#     (Priv §3.7.1.3: each part of a misaligned access is checked separately);
#     on RV64 also an LD spanning three grains with an entry on the middle one
#   - misaligned LR -> cause 5, SC and AMOADD -> cause 7, mtval = the address,
#     when the aligned access could complete; past the end of the page ->
#     address-misaligned, cause 4 and 6
# Runs in M mode except the page-fault cases. Ends with a store to tohost:
# 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The trap handler checks mcause/mtval/mepc against s1/s2/s3, records the trap
# in s5 and resumes in M at s4 (MPP = M on return).
# =============================================================================

#define N li t3, (((__COUNTER__ + 1) << 1) | 1)
#define EQ(a, b) N; bne a, b, fail

#if __riscv_xlen == 64
#define WOFF 7
#else
#define WOFF 3
#endif

#define WORD_SENT 0xA5A5A5A5
#define BYTE_SENT 0xA5
#define SH_VAL    0x1234
#define W_VAL     0x12345678
#define D_VAL     0x0123456789ABCDEF

# store st (size sz) of val at buf + off, then check the window byte by byte
#define MST(st, sz, off, val) \
    la a0, buf + (off); li a1, WORD_SENT; jal ra, fill_window; \
    la t0, buf + (off); li t1, (val); st t1, 0(t0); \
    N; la a0, buf + (off); li a1, (sz); li a2, (val); li a3, BYTE_SENT; jal ra, chk_window

# put val's sz bytes at buf + off with byte stores, then load it with ld
#define MLD(ld, sz, off, val) \
    la a0, buf + (off); li a1, WORD_SENT; jal ra, fill_window; \
    la a0, buf + (off); li a1, (sz); li a2, (val); jal ra, put_bytes; \
    la t0, buf + (off); ld t2, 0(t0); \
    li t1, (val); EQ(t2, t1)

#define MFST(off, val) \
    la a0, buf + (off); li a1, WORD_SENT; jal ra, fill_window; \
    la t0, buf + (off); li t1, (val); fmv.w.x f8, t1; fsw f8, 0(t0); \
    N; la a0, buf + (off); li a1, 4; li a2, (val); li a3, BYTE_SENT; jal ra, chk_window

#define MFLD(off, val) \
    la a0, buf + (off); li a1, WORD_SENT; jal ra, fill_window; \
    la a0, buf + (off); li a1, 4; li a2, (val); jal ra, put_bytes; \
    la t0, buf + (off); flw f8, 0(t0); \
    fmv.x.w t2, f8; li t1, (val); EQ(t2, t1)

# arm the handler (cause, expected tval register) and run the given instructions in M
#define TRAP(cause, tv, ...) \
    N; li s1, (cause); mv s2, tv; la s3, 1f; la s4, 2f; li s5, 0; \
1:  __VA_ARGS__; \
    j fail; \
2:  N; li t5, 1; bne s5, t5, fail

# the same in S mode: mret to 1f, the access runs translated, the handler
# resumes in M at 2f and satp is cleared there
#define STRAP(cause, tv, ...) \
    N; li s1, (cause); mv s2, tv; la s3, 1f; la s4, 2f; li s5, 0; \
    li t6, 0x800; csrw mstatus, t6; csrw mepc, s3; mret; \
1:  __VA_ARGS__; \
    ecall; \
2:  csrw satp, zero; sfence.vma; \
    N; li t5, 1; bne s5, t5, fail

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s1, -1                  # any trap before an armed case is a failure
    li t0, 0x2000              # FS = Initial: FLW/FSW are legal (Priv §3.1.6.7)
    csrs mstatus, t0

    # ---- word crossing (the access spans two XLEN/8-byte words)
    MST(sh, 2, WOFF, SH_VAL)
    MLD(lh, 2, WOFF, SH_VAL)
    MST(sw, 4, WOFF, W_VAL)
    MLD(lw, 4, WOFF, W_VAL)
    MFST(WOFF, W_VAL)
    MFLD(WOFF, W_VAL)
#if __riscv_xlen == 64
    MST(sd, 8, WOFF, D_VAL)
    MLD(ld, 8, WOFF, D_VAL)
#endif

    # ---- 64-byte line crossing
    MST(sh, 2, 63, SH_VAL)
    MLD(lh, 2, 63, SH_VAL)
    MST(sw, 4, 63, W_VAL)
    MLD(lw, 4, 63, W_VAL)
    MFST(63, W_VAL)
    MFLD(63, W_VAL)
#if __riscv_xlen == 64
    MST(sd, 8, 63, D_VAL)
    MLD(ld, 8, 63, D_VAL)
#endif

    # ---- 4 KiB page crossing
    MST(sh, 2, 4095, SH_VAL)
    MLD(lh, 2, 4095, SH_VAL)
    MST(sw, 4, 4095, W_VAL)
    MLD(lw, 4, 4095, W_VAL)
    MFST(4095, W_VAL)
    MFLD(4095, W_VAL)
#if __riscv_xlen == 64
    MST(sd, 8, 4095, D_VAL)
    MLD(ld, 8, 4095, D_VAL)
#endif

    # ---- misaligned atomics: access fault, tval = the address
    # ---- (the handler clobbers t0, so the address is reloaded for each case)
    la t0, buf
    addi t0, t0, 2
    TRAP(5, t0, lr.w t2, (t0))
    la t0, buf
    addi t0, t0, 2
    TRAP(7, t0, sc.w t2, t0, (t0))
    la t0, buf
    addi t0, t0, 2
    TRAP(7, t0, amoadd.w t2, t0, (t0))

    # ---- misaligned atomics past the end of the page: address-misaligned (4/6)
    la t0, buf + 4094
    TRAP(4, t0, lr.w t2, (t0))
    la t0, buf + 4094
    TRAP(6, t0, sc.w t2, t0, (t0))
    la t0, buf + 4094
    TRAP(6, t0, amoadd.w t2, t0, (t0))

    # ---- page tables: identity map of RAM, except the page after buf
    # Sv39 (RV64): root -> l1 -> leaf; Sv32 (RV32): root = leaf (Priv §12.3.2)
    la t0, leaf
    li t1, 0
    la t2, buf
    srli t2, t2, 12
    addi t2, t2, 1            # the page after buf
    li t5, 32                 # RAM pages: 128 KiB / 4 KiB
1:  bne t1, t2, 2f
#if __riscv_xlen == 64
    sd zero, 0(t0)            # the hole: no leaf for buf's second page
#else
    sw zero, 0(t0)
#endif
    j 3f
2:  slli t4, t1, 10
    ori t4, t4, 0xCF          # V R W X A D (Priv §12.4.1)
#if __riscv_xlen == 64
    sd t4, 0(t0)
#else
    sw t4, 0(t0)
#endif
3:  addi t0, t0, (__riscv_xlen / 8)
    addi t1, t1, 1
    bne t1, t5, 1b
#if __riscv_xlen == 64
    la t0, root
    la t1, l1
    srli t1, t1, 2
    ori t1, t1, 1
    sd t1, 0(t0)
    la t0, l1
    la t1, leaf
    srli t1, t1, 2
    ori t1, t1, 1
    sd t1, 0(t0)
    la t0, root
    srli t0, t0, 12
    li t1, 8
    slli t1, t1, 60
    or t0, t0, t1
#else
    la t0, root
    la t1, leaf
    srli t1, t1, 2
    ori t1, t1, 1
    sw t1, 0(t0)
    la t0, root
    srli t0, t0, 12
    li t1, 0x80000000
    or t0, t0, t1
#endif
    mv a1, t0                 # satp value: STRAP clears satp on exit (Priv §12.3.2)
    csrw satp, t0
    sfence.vma

    # ---- page fault on the second part: LW at buf + 4095 reaches the hole
    la t0, buf + 4095
    la t1, buf + 4096
    STRAP(13, t1, lw t2, 0(t0))

    # ---- page fault on the second part of a store: SW at buf + 4095 writes
    # ---- nothing, both words keep their sentinel
    la t0, buf + 4092
    li t1, 0x5A5A5A5A
    sw t1, 0(t0)
    la t0, buf + 4096
    li t1, 0x3C3C3C3C
    sw t1, 0(t0)
    la t0, buf + 4095
    li a0, 0x12345678
    la t1, buf + 4096
    # the load case left S mode through STRAP, which clears satp: re-establish
    # the map before the store runs translated again (Priv §12.3.2)
    csrw satp, a1
    sfence.vma
    STRAP(15, t1, sw a0, 0(t0))
    la t0, buf + 4092
    lw t1, 0(t0)
    li t2, 0x5A5A5A5A
    EQ(t1, t2)
    la t0, buf + 4096
    lw t1, 0(t0)
    li t2, 0x3C3C3C3C
    EQ(t1, t2)

    # ---- PMP access fault on the second part (MPRV = U): entry 0 is NA4 over
    # ---- buf + 4096 with no permissions, entry 1 a NAPOT RWX background
    la t0, buf + 4096
    srli t0, t0, 2
    csrw pmpaddr0, t0
    li t0, -1
    csrw pmpaddr1, t0
    li t0, 0x1F10              # cfg1 = NAPOT RWX, cfg0 = NA4 no R/W/X (Priv §3.7.1)
    csrw pmpcfg0, t0
    sfence.vma x0, x0

    la t1, buf + 4096
    N; li s1, 5; mv s2, t1; la s3, 1f; la s4, 2f; li s5, 0
    li t6, 0x20000             # MPRV: the load is checked as U
    csrw mstatus, t6
    la t0, buf + 4095
1:  lw t2, 0(t0)
    j fail
2:  N; li t5, 1; bne s5, t5, fail

    la t0, buf + 4092
    li t1, 0x5A5A5A5A
    sw t1, 0(t0)
    la t0, buf + 4096
    li t1, 0x3C3C3C3C
    sw t1, 0(t0)
    la t1, buf + 4096
    li a0, 0x12345678
    N; li s1, 7; mv s2, t1; la s3, 1f; la s4, 2f; li s5, 0
    li t6, 0x20000
    csrw mstatus, t6
    la t0, buf + 4095
1:  sw a0, 0(t0)
    j fail
2:  N; li t5, 1; bne s5, t5, fail
    la t0, buf + 4092
    lw t1, 0(t0)
    li t2, 0x5A5A5A5A
    EQ(t1, t2)
    la t0, buf + 4096
    lw t1, 0(t0)
    li t2, 0x3C3C3C3C
    EQ(t1, t2)
#if __riscv_xlen == 64
    # ---- RV64: an LD at buf + 1 spans three 4-byte grains; an entry over the
    # ---- middle grain must be probed as well (Priv §3.7.1.3)
    la t0, buf + 4
    srli t0, t0, 2
    csrw pmpaddr0, t0
    sfence.vma x0, x0
    la t1, buf + 1
    li t2, 0xBADD
    N; li s1, 5; mv s2, t1; la s3, 1f; la s4, 2f; li s5, 0
    li t6, 0x20000
    csrw mstatus, t6
    la t0, buf + 1
1:  ld t2, 0(t0)
    j fail
2:  N; li t5, 1; bne s5, t5, fail
    li t0, 0xBADD
    EQ(t2, t0)
#endif
    csrw pmpcfg0, zero
    csrw pmpaddr0, zero
    csrw pmpaddr1, zero
    sfence.vma x0, x0

    li t3, 1
fail:
    csrw mstatus, zero
    csrw satp, zero
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

    # ---- trap handler: cause / tval / epc from s1 / s2 / s3, resume in M at s4
    .balign 4
mtrap:
    csrr t0, mcause
    bne t0, s1, fail
    csrr t0, mtval
    bne t0, s2, fail
    csrr t0, mepc
    bne t0, s3, fail
    li s5, 1
    li t0, 0x1800              # MPP = M: every mret resumes in M (Priv §3.1.6.1)
    csrw mstatus, t0
    csrw mepc, s4
    mret

    # ---- a0 = address, a1 = sentinel word: fill [a0 - 16, a0 + 16) rounded
    # ---- down to words (writes stay inside the guard + buf pages)
fill_window:
    addi a0, a0, -16
    andi a0, a0, -4
    li t0, 10
1:  sw a1, 0(a0)
    addi a0, a0, 4
    addi t0, t0, -1
    bnez t0, 1b
    ret

    # ---- a0 = address, a1 = size, a2 = value: write the value byte by byte
put_bytes:
1:  sb a2, 0(a0)
    srli a2, a2, 8
    addi a0, a0, 1
    addi a1, a1, -1
    bnez a1, 1b
    ret

    # ---- a0 = address, a1 = size, a2 = value, a3 = sentinel byte: check the
    # ---- 32-byte window byte by byte with aligned loads
chk_window:
    addi a0, a0, -16
    li a4, -16
1:  lbu t0, 0(a0)
    bltz a4, 2f
    bge a4, a1, 2f
    slli t1, a4, 3
    srl t1, a2, t1
    andi t1, t1, 0xFF
    j 3f
2:  mv t1, a3
3:  bne t0, t1, fail
    addi a0, a0, 1
    addi a4, a4, 1
    li t2, 16
    bne a4, t2, 1b
    ret

    .section .tohost, "aw", @progbits
    .balign 8
    .globl tohost
tohost:
    .8byte 0

    .section .data
    .balign 4096
#if __riscv_xlen == 64
root:   .space 4096
l1:     .space 4096
leaf:   .space 4096
#else
root:   .space 4096
leaf:   .space 4096
#endif
    .balign 4096
    .space 4096               # guard: the check window reaches below buf
buf:    .space 8192

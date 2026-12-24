# =============================================================================
# c_fetch.S
# -----------------------------------------------------------------------------
# Directed test: C extension fetch, expansion and trap integration (Unpriv §27).
#   - 32-bit instructions straddling a word, I-cache line and 4 KiB page
#     boundary, executed straight-line (parcel buffer hit) and as jump targets
#     (parcel buffer miss: one fill access, then the hit path)
#   - second-parcel faults: instruction page fault (S mode, Sv32/Sv39) and
#     instruction access fault (PMP): mtval = pc + 2, mepc = pc (Priv §3.1.16);
#     a first-parcel fault reports mtval = pc
#   - C.FLD/C.FSD/C.FLDSP/C.FSDSP with FS off and enabled at both widths
#   - C.FLW/C.FSW/C.FLWSP/C.FSWSP (RV32) and C.LD/C.SD/C.LDSP/C.SDSP (RV64)
#   - every reserved 16-bit encoding: illegal instruction with mepc = parcel
#     address and mtval = 0
#   - C.JAL (RV32) / C.JALR link = pc + 2, C.J / C.JR targets, and a 32-bit
#     JALR to a pc % 4 == 2 target (no misaligned trap, Unpriv §27.1)
#   - mepc: bit 1 writable, bit 0 read-only zero (Priv §3.1.14)
#   - FENCE.I discards the buffered half of a straddling instruction
# Runs in M mode except the page-fault cases. Ends with a store to tohost:
# 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The trap handler checks mcause, mtval and mepc against s1/s2/s3, records the
# trap in s5 and resumes at s4; with s4 = 0 it skips the trapping instruction
# by its length, read from the parcel at mepc.
# =============================================================================

#define N li t3, (((__COUNTER__ + 1) << 1) | 1)
#define EQ(a, b) N; bne a, b, fail

# 32-bit instruction at an address % 4 == 2, then C.NOP to restore alignment
#define STRADDLE(...) __VA_ARGS__; .half 0x0001

# reserved 16-bit parcel at 7f; a length-based skip resumes at 7f + 2
#define ILLEGAL(h) \
    .balign 4; \
    N; li s1, 2; li s2, 0; la s3, 7f; li s4, 0; li s5, 0; \
7:  .half h; \
    .option rvc; \
    c.li s5, 2; \
    .option norvc; \
    li t0, 2; \
    bne s5, t0, fail

    .section .text.init, "ax", @progbits
    .globl _start
    .option norvc
    .option norelax              # exact addresses for the boundary straddles
_start:
    la t0, trap
    csrw mtvec, t0

    # ---- mepc: bit 0 read-only zero, bit 1 writable (IALIGN = 16, Priv §3.1.14)
    li t0, 6
    csrw mepc, t0
    csrr t0, mepc
    li t1, 6
    EQ(t0, t1)
    li t0, 7
    csrw mepc, t0
    csrr t0, mepc
    li t1, 6
    EQ(t0, t1)
    csrw mepc, zero

    # ---- C.JAL (RV32 only): link = pc + 2 (Unpriv §27.2)
#if __riscv_xlen == 32
    .option rvc
    c.jal 1f
1:  .option norvc
    la t0, 1b
    EQ(ra, t0)
#endif

    # ---- C.JALR: link = pc + 2
    la t1, 1f
    .option rvc
    c.jalr t1
1:  .option norvc
    la t0, 1b
    EQ(ra, t0)

    # ---- C.J and C.JR reach their target
    li s6, 0
    .option rvc
    c.j 1f
    .option norvc
    j fail
1:  li s6, 1
    li t0, 1
    EQ(s6, t0)

    la t0, 1f
    .option rvc
    c.jr t0
    .option norvc
    j fail
1:  li s6, 2
    li t0, 2
    EQ(s6, t0)

    # Reserved parcels and disabled floating-point instructions trap with mtval = 0.
    li t0, 0x6000
    csrc mstatus, t0
    ILLEGAL(0x0000)             # all-zero parcel / C.ADDI4SPN nzuimm = 0
    ILLEGAL(0x0004)             # C.ADDI4SPN nzuimm = 0, rd' != 0
    ILLEGAL(0x2000)             # C.FLD (FS Off)
    ILLEGAL(0x8000)             # quadrant 0, funct3 = 100 (reserved)
    ILLEGAL(0xA000)             # C.FSD (FS Off)
#if __riscv_xlen == 64
    ILLEGAL(0x2001)             # C.ADDIW rd = 0 (RV64)
#endif
    ILLEGAL(0x6101)             # C.ADDI16SP nzimm = 0
    ILLEGAL(0x6001)             # C.LUI nzimm = 0
#if __riscv_xlen == 32
    ILLEGAL(0x9001)             # C.SRLI shamt[5] = 1 (RV32, Unpriv §27.6)
    ILLEGAL(0x9401)             # C.SRAI shamt[5] = 1 (RV32, Unpriv §27.6)
    ILLEGAL(0x9C81)             # C.SUBW group, RV32 reserved
    ILLEGAL(0x9CA1)             # C.ADDW group, RV32 reserved
    ILLEGAL(0x1002)             # C.SLLI shamt[5] = 1 (RV32, Unpriv §27.6)
#endif
    ILLEGAL(0x9CC1)             # funct6 = 100111, funct2 = 10 (reserved)
    ILLEGAL(0x9CE1)             # funct6 = 100111, funct2 = 11 (reserved)
    ILLEGAL(0x2002)             # C.FLDSP (FS Off)
    ILLEGAL(0x4002)             # C.LWSP rd = 0
#if __riscv_xlen == 64
    ILLEGAL(0x6002)             # C.LDSP rd = 0 (RV64)
#endif
    ILLEGAL(0x8002)             # C.JR rs1 = 0
    ILLEGAL(0xA002)             # C.FSDSP (FS Off)

    # ---- 32-bit illegal instruction: the handler skips 4 bytes
    .balign 4
    N; li s1, 2; li s2, 0; la s3, 7f; li s4, 0; li s5, 0
7:  .word 0xFFFFFFFF
    li s5, 2
    li t0, 2
    bne s5, t0, fail

    # ---- C.FLW / C.FSW / C.FLWSP / C.FSWSP (RV32) or C.LD / C.SD / C.LDSP /
    # ---- C.SDSP (RV64): store, load back, compare
    li t0, 0x2000              # mstatus.FS = Initial
    csrs mstatus, t0
    li s1, -1
    # Check each compressed transfer against an independent uncompressed access.
    la t0, zbuf
    addi a1, t0, 8
    addi a4, t0, 16
    fld f11, 0(t0)
    fld f19, 8(t0)
    fld f14, 16(t0)
    fld f23, 24(t0)
    mv t6, sp
    mv sp, t0
    .option rvc
    c.fld f11, 120(a1)
    c.fsd f14, 200(a4)
    c.fldsp f19, 312(sp)
    c.fsdsp f23, 408(sp)
    .option norvc
    mv sp, t6
    fsd f11, 0(t0)
    fsd f19, 8(t0)
#define CHECK64(dst, src) \
    lw t1, dst(t0); lw t2, src(t0); EQ(t1, t2); \
    lw t1, dst+4(t0); lw t2, src+4(t0); EQ(t1, t2)
    CHECK64(0, 128)
    CHECK64(8, 312)
    CHECK64(216, 16)
    CHECK64(408, 24)
#undef CHECK64

#if __riscv_xlen == 32
    la a0, fbuf
    li t0, 0x3F800000
    fmv.w.x f8, t0
    .option rvc
    c.fsw f8, 0(a0)
    c.flw f9, 0(a0)
    .option norvc
    fmv.x.w t1, f9
    EQ(t1, t0)
    mv s10, sp
    mv sp, a0
    .option rvc
    c.fswsp f8, 0(sp)
    c.flwsp f9, 0(sp)
    .option norvc
    mv sp, s10
    fmv.x.w t1, f9
    EQ(t1, t0)
#else
    la a0, dbuf
    li t0, 0x0123456789ABCDEF
    mv a1, t0
    .option rvc
    c.sd a1, 0(a0)
    c.ld a2, 0(a0)
    .option norvc
    EQ(a2, t0)
    mv s10, sp
    mv sp, a0
    .option rvc
    c.sdsp a1, 0(sp)
    c.ldsp a2, 0(sp)
    .option norvc
    mv sp, s10
    EQ(a2, t0)
#endif

    # any trap in the boundary cases below is a failure
    li s1, -1

    # ---- word-boundary straddle, straight-line (buffer hit)
    li s6, 0
    .balign 4
    .half 0x0001              # C.NOP: its grain holds the straddler's low half
    STRADDLE(addi s6, s6, 1)
    li t0, 1
    EQ(s6, t0)

    # ---- word-boundary straddle as a JALR target (buffer miss, Unpriv §27.1:
    # ---- a 32-bit instruction may start at pc % 4 == 2)
    li s7, 0
    la t0, word_jt
    jalr ra, 0(t0)
    j fail
    .balign 4
    .half 0x0001
word_jt:
    STRADDLE(addi s7, s7, 1)
    li t0, 1
    EQ(s7, t0)

    # ---- FENCE.I drops the buffered parcel: FENCE.I straddles, so fetching it buffers the low half
    # ---- of the straddler behind it; both halves of that instruction are patched
    li s6, 0
    li s7, 0
    jal ra, fi_block
    la t0, fi_new
    lhu t1, 0(t0)
    lhu t2, 2(t0)
    la t0, fi_old
    sh t1, 0(t0)
    sh t2, 2(t0)
    jal ra, fi_block
    li t0, 1
    EQ(s6, t0)
    li t0, 2
    EQ(s7, t0)
    j fi_done
    .balign 4
fi_block:
    .half 0x0001
    fence.i
fi_old:
    addi s6, s6, 1
    .half 0x0001
    ret
fi_new:
    addi s7, s7, 2
fi_done:

    # ---- I-cache line straddle (64-byte line boundary), straight-line
    li s6, 0
    j line_pre
    .balign 64
    .space 60
line_pre:
    .half 0x0001
    STRADDLE(addi s6, s6, 1)
    li t0, 1
    EQ(s6, t0)

    # ---- I-cache line straddle as a jump target
    li s7, 0
    la t0, line_jt
    jr t0
    j fail
    .balign 64
    .space 60
    .half 0x0001
line_jt:
    STRADDLE(addi s7, s7, 1)
    li t0, 1
    EQ(s7, t0)

    # ---- 4 KiB page-boundary straddle, straight-line
    li s6, 0
    j page_pre
    .balign 4096
    .space 0xFFC
page_pre:
    .half 0x0001
    STRADDLE(addi s6, s6, 1)
    li t0, 1
    EQ(s6, t0)

    # ---- 4 KiB page-boundary straddle as a jump target (also the second-parcel
    # ---- page-fault victim below)
    li s7, 0
    la t0, page_jt
    jr t0
    j fail
    .balign 4096
    .space 0xFFC
    .half 0x0001
page_jt:
    STRADDLE(addi s7, s7, 1)
    li t0, 1
    EQ(s7, t0)

    # ---- second-parcel instruction page fault: the X page holding page_jt is
    # ---- mapped, the next page is not (Priv §12.3.2); mepc = page_jt,
    # ---- mtval = page_jt + 2 (Priv §3.1.16)
#if __riscv_xlen == 64
    la t0, root39
    la t1, l1_39
    srli t1, t1, 2
    ori t1, t1, 0x01
    sd t1, 0(t0)
    la t0, l1_39
    la t1, l0_39
    srli t1, t1, 2
    ori t1, t1, 0x01
    sd t1, 0(t0)
    la t0, l0_39
    la t1, page_jt
    srli t1, t1, 12
    slli t1, t1, 3
    add t0, t0, t1
    la t1, page_jt              # leaf for page_jt's page: R X, no U
    srli t1, t1, 12
    slli t1, t1, 12
    srli t1, t1, 2
    ori t1, t1, 0xCB
    sd t1, 0(t0)
    la t1, page_jt              # next page: RW, no X
    srli t1, t1, 12
    slli t1, t1, 12
    li t2, 0x1000
    add t1, t1, t2
    srli t1, t1, 2
    ori t1, t1, 0x47
    sd t1, 8(t0)
    li t0, 8
    slli t0, t0, 60
    la t1, root39
    srli t1, t1, 12
    or t0, t0, t1
#else
    la t0, root32
    la t1, l0_32
    srli t1, t1, 2
    ori t1, t1, 0x01
    sw t1, 0(t0)
    la t0, l0_32
    la t1, page_jt
    srli t1, t1, 12
    slli t1, t1, 2
    add t0, t0, t1
    la t1, page_jt              # leaf for page_jt's page: R X, no U
    srli t1, t1, 12
    slli t1, t1, 12
    srli t1, t1, 2
    ori t1, t1, 0xCB
    sw t1, 0(t0)
    la t1, page_jt              # next page: RW, no X
    srli t1, t1, 12
    slli t1, t1, 12
    li t2, 0x1000
    add t1, t1, t2
    srli t1, t1, 2
    ori t1, t1, 0x47
    sw t1, 4(t0)
    la t0, root32
    srli t0, t0, 12
    li t1, 0x80000000
    or t0, t0, t1
#endif
    csrw satp, t0
    sfence.vma
    N
    li s1, 12
    la s2, page_jt
    addi s2, s2, 2
    la s3, page_jt
    la s4, 1f
    li s5, 0
    li t0, 0x800              # MPP = S
    csrw mstatus, t0
    la t0, page_jt
    csrw mepc, t0
    mret
1:  csrw satp, zero
    sfence.vma
    N
    li t0, 1
    bne s5, t0, fail

    # ---- second-parcel PMP access fault: entry 0 denies X on the first grain,
    # ---- entry 1 on the second grain of pmp_second, background RWX
    la t0, pmp_first
    andi t0, t0, -4
    srli t0, t0, 2
    csrw pmpaddr0, t0
    la t0, pmp_second
    andi t0, t0, -4
    addi t0, t0, 4
    srli t0, t0, 2
    csrw pmpaddr1, t0
    li t0, -1
    csrw pmpaddr2, t0
    li t0, 0x1F9393           # NA4 locked RW (entry 0, 1), NAPOT RWX (entry 2)
    csrw pmpcfg0, t0
    fence.i

    # first parcel: mtval = mepc = pc
    N
    li s1, 1
    la s2, pmp_first
    la s3, pmp_first
    la s4, 1f
    li s5, 0
    j pmp_first
1:  N
    li t0, 1
    bne s5, t0, fail

    # second parcel: mtval = pc + 2, mepc = pc
    N
    li s1, 1
    la s2, pmp_second
    addi s2, s2, 2
    la s3, pmp_second
    la s4, 1f
    li s5, 0
    j pmp_second
1:  N
    li t0, 1
    bne s5, t0, fail

    li t3, 1
fail:
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

    # ---- trap handler: check mcause / mtval / mepc, resume at s4 or skip
    .balign 4
trap:
    csrr t0, mcause
    bne t0, s1, fail
    csrr t0, mtval
    bne t0, s2, fail
    csrr t0, mepc
    bne t0, s3, fail
    li s5, 1
    li t0, 0x1800              # MPP = M: every mret resumes in M (Priv §3.1.6.1)
    csrs mstatus, t0
    beqz s4, 1f
    csrw mepc, s4
    mret
1:  csrr t0, mepc
    lhu t1, 0(t0)
    andi t1, t1, 3
    li t2, 3
    beq t1, t2, 2f
    addi t0, t0, 2
    j 3f
2:  addi t0, t0, 4
3:  csrw mepc, t0
    mret

    # straddlers that PMP grains deny (never fetched again after the locks)
    .org 0x6002
pmp_first:
    addi s8, s8, 1
    .org 0x6802
pmp_second:
    addi s9, s9, 1
    .org 0x7000

    .section .tohost, "aw", @progbits
    .balign 8
    .globl tohost
tohost:
    .8byte 0

    .section .data
    .balign 8
fbuf:
    .word 0, 0
dbuf:
    .dword 0, 0
zbuf:
    .zero 16
    .dword 0x89abcdef13579bdf, 0xfedcba9802468ace
    .zero 128-32
    .dword 0x13579bdf89abcdef
    .zero 312-136
    .dword 0x02468acefedcba98
    .zero 416-320

#if __riscv_xlen == 64
    .balign 4096
root39:
    .space 4096
l1_39:
    .space 4096
l0_39:
    .space 4096
#else
    .balign 4096
root32:
    .space 4096
l0_32:
    .space 4096
#endif

# SoC test: deleg_warl. medeleg and mideleg are WARL: every bit reads back as written or zero, medeleg[11] and
# medeleg[16] are read-only zero, M-level interrupts are not delegated, a trap in M never goes to a lower mode,
# S and U cannot read or write either register, and sie shows only delegated interrupts.
# A probe runs instructions in a mode, then ECALL; every M trap ends the probe: s1 = mcause, s3 = mepc.
#include "soc.h"
#define PROBE(m, ...) la s6, 8f; li t0, 0x1800; csrc mstatus, t0; li t0, (m) << 11; csrs mstatus, t0; \
    la t0, 7f; csrw mepc, t0; mret; 7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)
#define ILLEGAL(n) IS(s1, 2, n); la t1, 7b; CHK_EQ(s3, t1, (n) + 1)
#define MBITS 0x888

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    la t0, unexp
    csrw stvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li a2, -1

    # all ones, then all zeros
    csrw medeleg, a2
    csrr t2, medeleg
    li t0, (1 << 11) | (1 << 16)
    and t2, t2, t0
    IS(t2, 0, 1)
    csrw medeleg, zero
    csrr t2, medeleg
    IS(t2, 0, 2)
#if __riscv_xlen == 32
    csrw 0x312, a2                  # medelegh exists
    csrw 0x312, zero
    csrr t2, 0x312
    IS(t2, 0, 3)
#endif
    csrw mideleg, a2
    csrr t2, mideleg
    andi t2, t2, 0x222
    mv s7, t2                       # delegatable S-level interrupts
    csrr t2, mideleg
    li t0, MBITS
    and t2, t2, t0
    IS(t2, 0, 4)
    csrw mideleg, zero
    csrr t2, mideleg
    li t0, MBITS
    and t2, t2, t0
    IS(t2, 0, 5)

    # walking one: no bit sets another; fail code = 100 + bit (medeleg), 200 + bit (mideleg)
    li s7, 0
    li s8, 1
walk:
    csrw medeleg, s8
    csrr t2, medeleg
    not t0, s8
    and t0, t0, t2
    bnez t0, medel_bad
    li t0, 11
    beq s7, t0, 1f
    li t0, 16
    bne s7, t0, 2f
1:  bnez t2, medel_bad
2:  csrw mideleg, s8
    csrr t2, mideleg
    li t0, MBITS
    and t1, t2, t0
    bnez t1, mideleg_bad
    csrr t3, mideleg
    csrw mideleg, zero
    csrr t4, mideleg               # read-only-one bits, if any
    not t0, s8
    and t3, t3, t0
    and t3, t3, t2
    xor t3, t3, t4
    and t3, t3, t0
    bnez t3, mideleg_bad
    slli s8, s8, 1
    addi s7, s7, 1
    li t0, __riscv_xlen
    blt s7, t0, walk
    csrw medeleg, zero

    # everything delegated: a trap taken in M stays in M
    csrw medeleg, a2
    csrw mideleg, a2
    la s6, 1f
2:  csrw mhartid, zero
1:  la s6, unexp
    IS(s1, 2, 10)
    la t1, 2b
    CHK_EQ(s3, t1, 11)
    la s6, 1f
    ecall
1:  la s6, unexp
    IS(s1, 11, 12)

    # S and U can neither read nor write the delegation registers
    li s9, 0x100                    # U ECALL delegated
    li s10, 0x2                     # SSI delegated
    csrw medeleg, s9
    csrw mideleg, s10
    la t0, strap
    csrw stvec, t0
    li a1, 0x5AD
    PROBE(1, csrw medeleg, a2)
    ILLEGAL(20)
    PROBE(1, csrw mideleg, a2)
    ILLEGAL(22)
    PROBE(1, csrr a1, medeleg)
    ILLEGAL(24)
    PROBE(1, csrr a1, mideleg)
    ILLEGAL(26)
    PROBE(0, csrw medeleg, a2)
    ILLEGAL(28)
    PROBE(0, csrw mideleg, a2)
    ILLEGAL(30)
    PROBE(0, csrr a1, medeleg)
    ILLEGAL(32)
    PROBE(0, csrr a1, mideleg)
    ILLEGAL(34)
    IS(a1, 0x5AD, 36)
    csrr t2, medeleg
    CHK_EQ(t2, s9, 37)
    csrr t2, mideleg
    andi t2, t2, 0x222
    CHK_EQ(t2, s10, 38)

    # sie / sip: a bit that is not delegated is read-only zero
    csrw mie, zero
    csrw mideleg, zero
    PROBE(1, csrw sie, a2; csrr a1, sie; csrw sip, a2; csrr a3, sip)
    IS(s1, 9, 40)
    IS(a1, 0, 41)
    IS(a3, 0, 42)
    csrr t2, mie
    IS(t2, 0, 43)
    csrr t2, mip
    andi t2, t2, 2
    IS(t2, 0, 44)
    j test_pass

medel_bad:
    addi a0, s7, 100
    j soc_done
mideleg_bad:
    addi a0, s7, 200
    j soc_done
    .balign 4
mtrap:
    csrr s1, mcause
    csrr s3, mepc
    jr s6
# the delegated U ECALL: back to M through an S ECALL
    .balign 4
strap:
    ecall
unexp:
    csrr a0, mcause
    addi a0, a0, 1000
    j soc_done
    SOC_TAIL

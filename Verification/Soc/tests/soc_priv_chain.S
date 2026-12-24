# SoC test: priv_chain. Reset mode, the M -> S -> U chain through MRET and SRET, and ECALL causes 8, 9, 11 with and
# without delegation. The mode after each return is read from the cause and the previous mode of the next trap.
# A probe runs instructions in a mode, then ECALL; every M trap ends the probe: s1 = mcause, s3 = mepc, s4 = mstatus.
# A delegated trap leaves a2 = scause, a3 = sepc, a4 = sstatus, s10 = 1 and ends with EBREAK (never delegated).
#include "soc.h"
#define PROBE(m, ...) li s10, 0; la s6, 8f; li t0, 0x1800; csrc mstatus, t0; li t0, (m) << 11; csrs mstatus, t0; \
    la t0, 7f; csrw mepc, t0; mret; 7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)
#define FIELD(reg, lsb, mask, val, n) srli t2, reg, lsb; andi t2, t2, mask; IS(t2, val, n)
# the probe ended by the ECALL at its end: mcause c, previous mode m
#define ENDED(c, m, n) IS(s1, c, n); la t1, 6b; CHK_EQ(s3, t1, (n) + 1); FIELD(s4, 11, 3, m, (n) + 2)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0

    # reset: M mode (M CSRs readable, ECALL cause 11), MIE = 0, MPRV = 0
    csrr t3, mstatus
    FIELD(t3, 3, 1, 0, 1)
    FIELD(t3, 17, 1, 0, 2)
    la s6, 1f
2:  ecall
1:  IS(s1, 11, 3)
    la t1, 2b
    CHK_EQ(s3, t1, 4)
    FIELD(s4, 11, 3, 3, 5)

    # MRET to M: MIE = MPIE, MPIE = 1, MPP = U, MPRV unchanged
    li t0, 0x21880                  # MPRV, MPP = M, MPIE
    csrs mstatus, t0
    la t0, 1f
    csrw mepc, t0
    mret
1:  csrr t3, mstatus
    li t0, 0x20008
    csrc mstatus, t0
    FIELD(t3, 3, 1, 1, 6)
    FIELD(t3, 7, 1, 1, 7)
    FIELD(t3, 11, 3, 0, 8)
    FIELD(t3, 17, 1, 1, 9)

    # no delegation: MRET to S and to U
    PROBE(1, nop)
    ENDED(9, 1, 10)
    PROBE(0, nop)
    ENDED(8, 0, 13)
    # MRET to a lower mode clears MPRV
    li t0, 0x20000
    csrs mstatus, t0
    PROBE(1, nop)
    FIELD(s4, 17, 1, 0, 16)

    # SRET from S to U: SPP = 0
    li a5, 0x100
    PROBE(1, csrc sstatus, a5; la t1, 1f; csrw sepc, t1; sret; 1: nop)
    ENDED(8, 0, 20)
    # SRET from S to S: SPP = 1, SIE = SPIE, SPIE = 1, SPP = U afterwards
    li a5, 0x2
    li a6, 0x120
    PROBE(1, csrc sstatus, a5; csrs sstatus, a6; la t1, 1f; csrw sepc, t1; sret; 1: csrr a7, sstatus)
    ENDED(9, 1, 23)
    FIELD(a7, 8, 1, 0, 26)
    FIELD(a7, 1, 1, 1, 27)
    FIELD(a7, 5, 1, 1, 28)
    csrci mstatus, 2

    # delegate the U ECALL: U -> S (cause 8), then S -> M by the EBREAK that ends the S handler
    li t0, 0x100
    csrw medeleg, t0
    csrr t3, medeleg
    IS(t3, 0x100, 30)
    csrsi mstatus, 2                # SIE = 1, so SPIE must be 1
    PROBE(0, nop)
    IS(s10, 1, 31)
    IS(a2, 8, 32)
    la t1, 6b
    CHK_EQ(a3, t1, 33)
    FIELD(a4, 8, 1, 0, 34)
    FIELD(a4, 5, 1, 1, 35)
    FIELD(a4, 1, 1, 0, 36)
    IS(s1, 3, 37)
    FIELD(s4, 11, 3, 1, 38)
    csrci mstatus, 2
    PROBE(0, nop)
    FIELD(a4, 5, 1, 0, 39)
    IS(a2, 8, 40)
    # the S ECALL stays in M, and so does the M ECALL
    PROBE(1, nop)
    IS(s10, 0, 41)
    ENDED(9, 1, 42)
    li s10, 0
    la s6, 1f
    ecall
1:  IS(s1, 11, 45)
    IS(s10, 0, 46)

    # delegate the S ECALL (cause 9, taken horizontally) and try the M ECALL bit
    li t0, 0xB00
    csrw medeleg, t0
    csrr t3, medeleg
    IS(t3, 0x300, 47)               # bit 11 reads zero
    PROBE(1, nop)
    IS(s10, 1, 50)
    IS(a2, 9, 51)
    la t1, 6b
    CHK_EQ(a3, t1, 52)
    FIELD(a4, 8, 1, 1, 53)
    IS(s1, 3, 54)
    PROBE(0, nop)
    IS(a2, 8, 55)
    FIELD(a4, 8, 1, 0, 56)
    li s10, 0
    la s6, 1f
    ecall
1:  IS(s1, 11, 57)
    IS(s10, 0, 58)
    j test_pass

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s3, mepc
    csrr s4, mstatus
    jr s6
    .balign 4
strap:
    csrr a2, scause
    csrr a3, sepc
    csrr a4, sstatus
    li s10, 1
    ebreak
unexp:
    csrr a0, mcause
    addi a0, a0, 1000
    j soc_done
    SOC_TAIL

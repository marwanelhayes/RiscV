# soc_user_traps. U mode with SUM = 1 and MXR = 1: with medeleg set, the illegal instruction and the load, store and
# fetch access faults of U code enter S mode with the right scause and stval, and SUM and MXR change no U access.
#include "soc.h"
#define HOLE 0x40000000                 /* no device answers here */
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)
# runs the instructions in U mode; the S handler returns to the next line in M mode through ECALL
#define PROBE(cause, tval, n, ...) \
    la s6, 8f; \
    la t0, 7f; \
    csrw mepc, t0; \
    li t0, 0x1800; \
    csrc mstatus, t0; \
    mret; \
7:  __VA_ARGS__; \
8:  IS(s1, cause, n); \
    CHK_EQ(s2, tval, (n) + 1); \
    IS(s3, 0, (n) + 2)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li t0, (1 << 1) | (1 << 2) | (1 << 5) | (1 << 7)
    csrw medeleg, t0
    li t0, 0xC0000                  # SUM, MXR
    csrs mstatus, t0
    li a0, HOLE

    PROBE(5, a0, 1, lw a1, 0(a0))
    PROBE(7, a0, 4, sw a1, 0(a0))
    PROBE(1, a0, 7, jr a0)
    PROBE(2, s4, 10, csrr a1, sscratch)
    la a1, word
    lw a2, 0(a1)
    IS(a2, 0x600D, 13)
    j test_pass

# S mode: s1 = scause, s2 = stval, s3 = sstatus.SPP (0 = from U). An illegal instruction may report 0 or its bits.
    .balign 4
strap:
    csrr s1, scause
    csrr s2, stval
    csrr s3, sstatus
    andi s3, s3, 0x100
    mv s4, s2
    ecall
# M mode: only the ECALL of the S handler arrives here.
    .balign 4
mtrap:
    csrr t0, mcause
    li t1, 9
    bne t0, t1, 1f
    jr s6
1:  addi a0, t0, 1000
    j soc_done
    SOC_TAIL

    .data
    .balign 8
word: .word 0x600D

# SoC test: fence. A DRAM store, FENCE and an msip write: the handler sees the stored word. A device write, FENCE and a
# DRAM load that misses, and a device load, FENCE and a DRAM store: each value is the one of program order.
# s3 = interrupts taken, s4 = the word the handler expects, s6 = pass number.
#include "soc.h"
#define PASSES 8
#define GAP 256

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s0, CLINT_BASE
    li s1, CLINT_MTIMECMP
    li s3, 0
    li s6, 0
    la s7, lines
    la s8, words
    li t0, 0x8
    csrw mie, t0
    csrsi mstatus, 8
pass:
    addi s6, s6, 1
    # memory store, FENCE, device write
    li s4, 0x1000
    add s4, s4, s6
    sw s4, 0(s7)
    fence
    li t0, 1
    sw t0, 0(s0)
1:  bne s3, s6, 1b
    # device write, FENCE, memory load that misses
    li t0, 0x2000
    add t0, t0, s6
    sw t0, 0(s1)
    fence
    lw t1, 0(s8)
    li t2, 0x5AD
    CHK_EQ(t1, t2, 2)
    # memory store that misses, FENCE, device read
    sw s6, GAP / 2(s7)
    fence
    lw t1, 0(s1)
    CHK_EQ(t1, t0, 3)
    # device read, FENCE, memory store
    fence
    sw t1, GAP(s7)
    lw t2, GAP(s7)
    CHK_EQ(t2, t0, 4)
    addi s7, s7, 2 * GAP
    addi s8, s8, GAP
    li t0, PASSES
    bne s6, t0, pass
    j test_pass

    .balign 4
mtrap:
    csrr t5, mcause
    bgez t5, 2f
    lw t5, 0(s7)
    bne t5, s4, 2f
    sw zero, 0(s0)
    addi s3, s3, 1
    mret
2:  li a0, 1
    j soc_done
    SOC_TAIL

    .data
    .balign GAP
words:
    .rept PASSES
    .word 0x5AD
    .balign GAP
    .endr
    .bss
    .balign GAP
lines: .skip 2 * GAP * PASSES

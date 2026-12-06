# SoC test 7: mmio_faults (M mode; PMA applies in every mode). Each case checks mcause, mtval and that
# the trap happened exactly once:
#   fetch from UART -> 1, AMO to CLINT -> 7, LR to CLINT -> 5, store to ROM -> 7,
#   load from an I/O hole -> 5 (bus SLVERR), store to an I/O hole -> 7, load above DRAM -> 5,
#   misaligned load from UART -> 5 (I/O is not split, Unpriv §2.6).
# I/O hole = 0x00101000 (inside [IoBase, IoLimit), no device, SLVERR); above DRAM = 0x84000000.
# Spike: LR/ROM-store/hole/above-DRAM/fetch behave per spec. AMO to CLINT: stock Spike performs the
# MMIO access (no fault); checked on the bench only (SPIKE_STANDALONE skips it). The misaligned
# UART load is checked on the bench only too (SPIKE_STANDALONE skips it).
#include "soc.h"
#define HOLE   0x00101000
#define ABOVE  0x84000000
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap_skip
    csrw mtvec, t0
    li s5, 0
    li s7, DRAM_BASE
    # sentinel in DRAM, checked at the end (a faulting store must not reach memory)
    la s8, sentinel
    li t0, 0x5A5A5A5A
    sw t0, 0(s8)

    # 8: LR to CLINT -> 5
    li s0, CLINT_BASE
    li s5, 0
    lr.w t1, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 1)
    li t0, 5
    CHK_EQ(s1, t0, 2)
    CHK_EQ(s2, s0, 3)

#ifndef SPIKE_STANDALONE
    # AMO to CLINT msip -> 7
    li s5, 0
    li t2, 1
    amoadd.w t1, t2, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 4)
    li t0, 7
    CHK_EQ(s1, t0, 5)
    CHK_EQ(s2, s0, 6)
    lw t1, MSIP(s0)
    CHK_EQ(t1, zero, 7)            # the AMO did not write
#endif

    # store to ROM -> 7
    li s0, ROM_BASE
    li s5, 0
    li t2, 0x1234
    sw t2, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 8)
    li t0, 7
    CHK_EQ(s1, t0, 9)
    CHK_EQ(s2, s0, 10)

    # load from an I/O hole -> 5
    li s0, HOLE
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 11)
    li t0, 5
    CHK_EQ(s1, t0, 12)
    CHK_EQ(s2, s0, 13)

    # store to an I/O hole -> 7
    li s5, 0
    sw t2, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 14)
    li t0, 7
    CHK_EQ(s1, t0, 15)
    CHK_EQ(s2, s0, 16)

    # load above DRAM -> 5
    li s0, ABOVE
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 17)
    li t0, 5
    CHK_EQ(s1, t0, 18)
    CHK_EQ(s2, s0, 19)

    # fetch from UART -> 1 (mepc = mtval = target; ra = return address left by jalr)
    la t0, ftrap
    csrw mtvec, t0
    li s5, 0
    li s0, UART_BASE
    jalr ra, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 20)
    li t0, 1
    CHK_EQ(s1, t0, 21)
    CHK_EQ(s2, s0, 22)
    CHK_EQ(s3, s0, 23)             # mepc

    # misaligned load from UART -> 5 (never split: the access has side effects)
#ifndef SPIKE_STANDALONE
    la t0, mtrap_skip
    csrw mtvec, t0
    li s0, UART_BASE
    addi s0, s0, 1
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 24)
    li t0, 5
    CHK_EQ(s1, t0, 25)
    CHK_EQ(s2, s0, 26)
#endif

    lw t1, 0(s8)
    li t0, 0x5A5A5A5A
    CHK_EQ(t1, t0, 27)
    j test_pass

ftrap:
    csrr s1, mcause
    csrr s2, mtval
    csrr s3, mepc
    addi s5, s5, 1
    csrw mepc, ra
    mret
    M_TRAP_SKIP
    SOC_TAIL
    .data
    .balign 8
sentinel: .word 0

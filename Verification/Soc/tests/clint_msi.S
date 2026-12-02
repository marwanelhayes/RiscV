# SoC test 4: clint_msi. msip bit 0 only (31:1 read 0); mip.MSIP follows msip; msip = 1 -> MSI taken
# (mcause = interrupt|3), cleared -> no more interrupts. Validated on Spike.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s0, CLINT_BASE
    li s3, 0
    lw t0, MSIP(s0)
    CHK_EQ(t0, zero, 1)
    li t0, -1
    sw t0, MSIP(s0)                # MIE = 0: only the pending bit changes
    lw t1, MSIP(s0)
    li t2, 1
    CHK_EQ(t1, t2, 2)              # bits 31:1 read 0
    csrr t1, mip
    andi t1, t1, 8
    li t2, 8
    CHK_EQ(t1, t2, 3)
    sw zero, MSIP(s0)
    csrr t1, mip
    andi t1, t1, 8
    CHK_EQ(t1, zero, 4)
    CHK_EQ(s3, zero, 5)            # nothing was taken
    li t0, 8
    csrw mie, t0
    csrsi mstatus, 8
    li t0, 1
    sw t0, MSIP(s0)
1:  beqz s3, 1b                    # interrupt arrives within a few instructions
    MK_INTR(t0, 3)
    CHK_EQ(s1, t0, 6)
    li t2, 1
    CHK_EQ(s3, t2, 7)
    lw t1, MSIP(s0)
    CHK_EQ(t1, zero, 8)            # handler cleared it
    csrr t1, mip
    andi t1, t1, 8
    CHK_EQ(t1, zero, 9)
    li t4, 200
2:  addi t4, t4, -1                # no further interrupt
    bnez t4, 2b
    li t2, 1
    CHK_EQ(s3, t2, 10)
    # second round: set, then clear before MIE (masked): MIE off, nothing taken
    csrci mstatus, 8
    li t0, 1
    sw t0, MSIP(s0)
    sw zero, MSIP(s0)
    csrsi mstatus, 8
    nop
    nop
    CHK_EQ(s3, t2, 11)
    j test_pass

mtrap:
    csrr s1, mcause
    addi s3, s3, 1
    li s4, CLINT_BASE
    sw zero, MSIP(s4)
    mret
    SOC_TAIL

# Sweep the low-word carry and reject either direction of a torn timer read.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    li s8, CLINT_BASE + MTIMECMP
    li s9, CLINT_BASE + MTIME
    li t0, -1
    sw t0, 4(s8)
    sw t0, 0(s8)
#if __riscv_xlen == 64
    li t0, 0x1000
    sd t0, 0(s9)
    # Both deadlines are in the future. The mixed deadline would be zero.
    li t1, 0xffffffff
    sd t1, 0(s8)
    li t2, 0x100000000
    sd t2, 0(s8)
    ld t3, 0(s8)
    CHK_EQ(t2, t3, 1)
    csrr t3, mip
    andi t3, t3, 0x80
    CHK_EQ(t3, zero, 2)
    li t0, -1
    sd t0, 0(s8)
    li s0, 0xfffffff0
    li s3, 256
    li s4, 0x10000
1:  sd s0, 0(s9)
    ld t1, 0(s9)
    sub t2, t1, s0
    bltu t2, s4, 2f
    FAIL(3)
2:  addi s0, s0, 1
    # A 17-value sweep changes the phase of the low read relative to the RTC edge.
    srli t3, s0, 32
    beqz t3, 3f
    li s0, 0xffffffef
3:
    addi s3, s3, -1
    bnez s3, 1b
#else
    sw zero, 4(s9)
    li t0, -16
    sw t0, 0(s9)
    li t4, 1
1:  lw t1, 4(s9)
    lw t2, 0(s9)
    lw t3, 4(s9)
    bne t1, t3, 1b
    beqz t1, 1b
    CHK_EQ(t1, t4, 4)
    srli t2, t2, 16
    CHK_EQ(t2, zero, 5)
#endif
    j test_pass
    SOC_TAIL

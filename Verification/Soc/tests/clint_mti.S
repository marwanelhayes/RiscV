# SoC test 3: clint_mti. mtimecmp write order (hi = ~0, lo, hi), WFI, machine timer interrupt taken,
# mcause = interrupt|7, mtimecmp moved away drops MTIP; mtime read hi-lo-hi across a 2^32 carry;
# RV64: 64-bit mtimecmp access splits into two APB beats. Spike: mtimecmp resets to 0 there, so the
# reset-value check is bench-only; everything else is validated.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s8, CLINT_BASE + 0x4000    # mtimecmp lo/hi at 0/4
    li s9, CLINT_BASE + 0xC000    # mtime lo/hi at -8/-4 (0xBFF8/0xBFFC)
    li s3, 0                       # handler flag
    li t3, -1
#ifndef SPIKE_STANDALONE
    lw t0, 0(s8)
    CHK_EQ(t0, t3, 1)              # reset: mtimecmp = all ones
    lw t0, 4(s8)
    CHK_EQ(t0, t3, 2)
    lw t0, -4(s9)
    CHK_EQ(t0, zero, 3)            # mtime[63:32] still 0 shortly after reset
#endif
    sw t3, 4(s8)          # park the compare first
    # mtime hi-lo-hi read, then monotonic
    jal ra, read_mtime             # t1 = lo, t2 = hi
    mv s6, t1
    jal ra, read_mtime
    bgeu t1, s6, 2f                # mtime never goes backwards (no carry this early)
    FAIL(4)
2:
    # arm: mtimecmp = mtime + 400 (mtime is far from a carry here)
    jal ra, read_mtime
    addi t1, t1, 400
    li t3, -1
    sw t3, 4(s8)
    sw t1, 0(s8)
    sw t2, 4(s8)
    csrr t0, mip
    andi t0, t0, 0x80
    CHK_EQ(t0, zero, 5)            # not reached yet (400 ticks)
    li t0, 0x80
    csrw mie, t0
    csrsi mstatus, 8               # MIE
1:  wfi
    beqz s3, 1b
    csrci mstatus, 8
    MK_INTR(t0, 7)
    CHK_EQ(s1, t0, 6)
    csrr t0, mip
    andi t0, t0, 0x80
    CHK_EQ(t0, zero, 7)            # handler moved the compare away
    jal ra, read_mtime
    lw t3, 0(s8)
    li t4, -1
    CHK_EQ(t3, t4, 8)
    # mtime write + carry: hi = 0, lo = 0xFFFFFF00, wait for the carry, hi-lo-hi read gives hi = 1
    sw zero, -4(s9)
    li t0, 0xFFFFFF00
    sw t0, -8(s9)
1:  jal ra, read_mtime
    beqz t2, 1b
    li t0, 1
    CHK_EQ(t2, t0, 9)
    li t0, 0x100000
    bltu t1, t0, 2f                # lo restarted near 0
    FAIL(10)
2:
#if __riscv_xlen == 64
    li t0, -1
    sd t0, 0(s8)            # one 64-bit store = two APB beats, low word first
    ld t1, 0(s8)
    CHK_EQ(t1, t0, 11)
    lw t1, 0(s8)
    CHK_EQ(t1, t0, 12)             # sign-extended 0xFFFFFFFF
    li t0, 0x12345678
    sd t0, 0(s8)
    ld t1, 0(s8)
    CHK_EQ(t1, t0, 13)
    li t0, -1
    sd t0, 0(s8)
#endif
    j test_pass

# t1 = mtime[31:0], t2 = mtime[63:32], consistent (hi-lo-hi)
read_mtime:
1:  lw t2, -4(s9)
    lw t1, -8(s9)
    lw t4, -4(s9)
    bne t2, t4, 1b
    ret

mtrap:
    csrr s1, mcause
    li s3, 1
    li t6, -1
    sw t6, 4(s8)                   # compare := max (hi first)
    sw t6, 0(s8)
    mret
    SOC_TAIL

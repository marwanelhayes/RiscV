# SoC test 1: rom_boot. Reset at 0x1000 runs the boot ROM, which must arrive here (0x80000000) with
# a0 = mhartid = 0, a1 = 0, t0 = 0x80000000 zero-extended (RV64: slli, not lui). Nothing may touch
# a0, a1, t0 before the checks. The ROM words are read back as data (ROM is readable, cacheable).
# Spike: the ROM differs and a1 = DTB, so the a1 and ROM-word checks are bench-only.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    bnez a0, 1f                    # a0 = mhartid = 0
    j 2f
1:  FAIL(1)
2:
#ifndef SPIKE_STANDALONE
    beqz a1, 3f                    # a1 = 0 (card open question 4)
    FAIL(2)
3:
#endif
    la t1, _start
    li t2, DRAM_BASE
    CHK_EQ(t1, t2, 3)              # linked and running at the DRAM base
    CHK_EQ(t0, t2, 4)              # t0 left by the ROM jump: exactly 0x80000000, not sign-extended
    csrr t3, mhartid
    CHK_EQ(t3, zero, 5)
#ifndef SPIKE_STANDALONE
    li t3, ROM_BASE
#if __riscv_xlen == 64
    lwu t4, 0(t3)                  # bit 31 set: lw would sign-extend, li does not
#else
    lw t4, 0(t3)
#endif
    li t5, 0xf1402573              # csrr a0, mhartid
    CHK_EQ(t4, t5, 6)
    lw t4, 4(t3)
    li t5, 0x00000593              # li a1, 0
    CHK_EQ(t4, t5, 7)
    lw t4, 8(t3)
    li t5, 0x00100293              # li t0, 1
    CHK_EQ(t4, t5, 8)
    lw t4, 12(t3)
    li t5, 0x01f29293              # slli t0, t0, 31
    CHK_EQ(t4, t5, 9)
    lw t4, 16(t3)
    li t5, 0x00028067              # jr t0
    CHK_EQ(t4, t5, 10)
#endif
    j test_pass
    SOC_TAIL

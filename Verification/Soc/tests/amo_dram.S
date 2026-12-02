# SoC test 10: amo_dram. AMO + LR/SC in DRAM through the fused bus. A spinlock (amoswap.aq / .rl)
# guards a counter incremented with LR/SC while two code blocks 512 B apart (same I-cache set) are called
# between steps, so instruction refills interleave with the atomics. Then every AMO opcode with its
# returned value and result, SC without a reservation fails, and on RV64 the .d forms.
# Spike: validated (DRAM is reservable memory there).
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s0, lock
    la s1, counter
    la s2, word
    li s3, 20
loop:
    li t1, 1
1:  amoswap.w.aq t0, t1, (s0)
    bnez t0, 1b                    # spin until the lock was 0
    jal ra, far_a
2:  lr.w t2, (s1)
    addi t2, t2, 1
    sc.w t3, t2, (s1)
    bnez t3, 2b
    jal ra, far_b
    amoswap.w.rl zero, zero, (s0)
    addi s3, s3, -1
    bnez s3, loop
    lw t0, 0(s1)
    li t1, 20
    CHK_EQ(t0, t1, 1)
    lw t0, 0(s0)
    CHK_EQ(t0, zero, 2)
    # every AMO: rd returns the old value, memory gets the result
    li t0, 0x0F0F0F0F
    sw t0, 0(s2)
    li t1, 1
    amoadd.w t2, t1, (s2)
    CHK_EQ(t2, t0, 3)
    lw t3, 0(s2)
    li t4, 0x0F0F0F10
    CHK_EQ(t3, t4, 4)
    li t1, 0xFF
    amoand.w t2, t1, (s2)
    CHK_EQ(t2, t4, 5)
    lw t3, 0(s2)
    li t4, 0x10
    CHK_EQ(t3, t4, 6)
    li t1, 0x0F
    amoor.w t2, t1, (s2)
    lw t3, 0(s2)
    li t4, 0x1F
    CHK_EQ(t3, t4, 7)
    li t1, 0xFF
    amoxor.w t2, t1, (s2)
    lw t3, 0(s2)
    li t4, 0xE0
    CHK_EQ(t3, t4, 8)
    li t1, -1
    amomax.w t2, t1, (s2)          # signed: -1 < 0xE0, stays
    lw t3, 0(s2)
    CHK_EQ(t3, t4, 9)
    amomin.w t2, t1, (s2)          # -1
    lw t3, 0(s2)
    CHK_EQ(t3, t1, 10)
    li t1, 5
    amomaxu.w t2, t1, (s2)         # unsigned: 0xFFFFFFFF stays
    lw t3, 0(s2)
    li t4, -1
    CHK_EQ(t3, t4, 11)
    amominu.w t2, t1, (s2)         # 5
    lw t3, 0(s2)
    CHK_EQ(t3, t1, 12)
    li t1, 9
    amoswap.w t2, t1, (s2)
    li t4, 5
    CHK_EQ(t2, t4, 13)
    lw t3, 0(s2)
    CHK_EQ(t3, t1, 14)
    # SC without a reservation fails and does not write
    li t1, 77
    sc.w t2, t1, (s2)
    CHK_NE(t2, zero, 15)
    lw t3, 0(s2)
    li t4, 9
    CHK_EQ(t3, t4, 16)
    # SC right after its own successful SC: the reservation is gone
    lr.w t2, (s2)
    sc.w t3, t1, (s2)
    CHK_EQ(t3, zero, 17)
    sc.w t3, t4, (s2)
    CHK_NE(t3, zero, 18)
    lw t3, 0(s2)
    CHK_EQ(t3, t1, 19)
#if __riscv_xlen == 64
    la s4, dword
    li t0, 0x100000001
    sd t0, 0(s4)
    li t1, 3
    amoadd.d t2, t1, (s4)
    CHK_EQ(t2, t0, 20)
    ld t3, 0(s4)
    addi t4, t0, 3
    CHK_EQ(t3, t4, 21)
    lr.d t2, (s4)
    addi t2, t2, 1
    sc.d t3, t2, (s4)
    CHK_EQ(t3, zero, 22)
    ld t3, 0(s4)
    addi t4, t4, 1
    CHK_EQ(t3, t4, 23)
    li t1, -1
    amomaxu.d t2, t1, (s4)         # all ones wins unsigned
    ld t3, 0(s4)
    CHK_EQ(t3, t1, 24)
#endif
    j test_pass

    .balign 512
far_a:
    .rept 40
    nop
    .endr
    ret
    .balign 512
far_b:
    .rept 40
    nop
    .endr
    ret
    SOC_TAIL
    .data
    .balign 8
lock:    .word 0
counter: .word 0
word:    .word 0
    .balign 8
dword:   .dword 0

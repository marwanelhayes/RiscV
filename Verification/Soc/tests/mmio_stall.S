# SoC test 9: mmio_stall. 16 RX bytes (0x30..0x3F, mmio_stall.rx) wait in the UART FIFO. Sixteen uncached
# RBR reads run back to back, each the LAST instruction of a 64-byte block, so the next (cold) block is an
# I-cache miss that freezes the pipeline while the uncached read is in flight. Every byte must be read
# exactly once: the stored sequence is 0x30..0x3F in order and the FIFO is empty afterwards
# (LSR.DR = 0; a duplicated read would shift the sequence, a dropped read would leave data in the FIFO).
# Spike: RX injection and the I-cache are bench-only; not validatable.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    li s0, UART_BASE
    li t0, 0x07
    sb t0, U_FCR(s0)
    li t0, 0x03
    sb t0, U_LCR(s0)
1:  lbu t0, U_LSR(s0)
    andi t0, t0, 1
    beqz t0, 1b
    li t4, 4000                    # let all 16 bytes arrive
2:  addi t4, t4, -1
    bnez t4, 2b
    la s1, buf
    addi s1, s1, -1
    j chunks
    .balign 64
chunks:
    .rept 16
    addi s1, s1, 1
    sb t0, 0(s1)
    .rept 13
    nop
    .endr
    lbu t0, U_RBR(s0)
    .endr
    addi s1, s1, 1
    sb t0, 0(s1)
    lbu t1, U_LSR(s0)
    andi t1, t1, 1
    CHK_EQ(t1, zero, 1)            # FIFO empty
    la s1, buf
    li t2, 0x30
    li t3, 16
3:  lbu t0, 1(s1)
    CHK_EQ(t0, t2, 2)              # in order, once each
    addi s1, s1, 1
    addi t2, t2, 1
    addi t3, t3, -1
    bnez t3, 3b
    j test_pass
    SOC_TAIL
    .data
buf: .space 32

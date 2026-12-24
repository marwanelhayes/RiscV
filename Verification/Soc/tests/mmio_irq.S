# SoC test: mmio_irq. A machine timer interrupt is armed 1..24 mtime ticks ahead, then a PLIC claim or a UART RBR read
# follows, so that over the sweep the interrupt rises while the read is outstanding. Every read must reach the device
# exactly once: each claim returns the UART source (a second read would return 0) and the 16 RX bytes (0x40..0x4F,
# mmio_irq.rx) come out in order with an empty FIFO at the end (a second read would drop one).
# s3 = interrupts taken, s5 = arm distance in mtime ticks, s6 = next expected byte.
#include "soc.h"
# arm the timer s5 ticks ahead, read the register, then wait for the interrupt
#define READ_UNDER_IRQ(op, addr) addi s7, s3, 1; lw t0, 0(s8); add t0, t0, s5; sw t0, 0(s9); op a1, addr; \
    9: bne s3, s7, 9b

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s3, 0
    li s0, UART_BASE
    li s4, PLIC_CLAIM(0)
    li t0, 0x07
    sb t0, U_FCR(s0)
    li t0, 0x03
    sb t0, U_LCR(s0)
    li t0, 1
    sb t0, U_IER(s0)
    li t1, PLIC_PRIORITY(UART_IRQ)
    sw t0, 0(t1)
    li t1, PLIC_THRESHOLD(0)
    sw zero, 0(t1)
    li t0, 1 << UART_IRQ
    li t1, PLIC_ENABLE(0)
    sw t0, 0(t1)
1:  lbu t0, U_LSR(s0)
    andi t0, t0, 1
    beqz t0, 1b
    li t4, 8000                    # let all 16 bytes arrive
2:  addi t4, t4, -1
    bnez t4, 2b
    li s8, CLINT_MTIME
    li s9, CLINT_MTIMECMP
    li t0, -1
    sw t0, 0(s9)
    sw zero, 4(s9)
    li t0, 0x80
    csrw mie, t0
    csrsi mstatus, 8

    li s5, 1
    li s10, 25
    li s11, UART_IRQ
3:  READ_UNDER_IRQ(lw, 0(s4))
    CHK_EQ(a1, s11, 10)
    sw a1, 0(s4)
    addi s5, s5, 1
    bne s5, s10, 3b

    li s5, 1
    li s6, 0x40
    li s10, 17
4:  READ_UNDER_IRQ(lbu, U_RBR(s0))
    CHK_EQ(a1, s6, 20)
    addi s6, s6, 1
    addi s5, s5, 1
    bne s5, s10, 4b
    lbu t1, U_LSR(s0)
    andi t1, t1, 1
    CHK_EQ(t1, zero, 2)            # FIFO empty
    j test_pass

    .balign 4
mtrap:
    csrr t5, mcause
    bgez t5, 1f
    li t5, -1
    sw t5, 0(s9)
    addi s3, s3, 1
    mret
1:  li a0, 3
    j soc_done
    SOC_TAIL

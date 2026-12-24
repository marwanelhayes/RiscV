# SoC test: x0_load. A device load with rd = x0 still makes its access: it consumes a received byte (0x31..0x33,
# soc_x0_load.rx) and it claims the UART source at the PLIC, so the next claim returns 0 until the completion.
#include "soc.h"

    .section .text.init, "ax", @progbits
    .globl _start
_start:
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
    li t4, 4000                    # let all 3 bytes arrive
2:  addi t4, t4, -1
    bnez t4, 2b

    lw x0, 0(s4)                   # claims the source
    lw a1, 0(s4)
    CHK_EQ(a1, zero, 1)
    li t2, UART_IRQ
    sw t2, 0(s4)
    lw a1, 0(s4)
    CHK_EQ(a1, t2, 2)
    sw a1, 0(s4)

    lbu x0, U_RBR(s0)              # drops 0x31
    lbu a1, U_RBR(s0)
    li t2, 0x32
    CHK_EQ(a1, t2, 3)
    lbu x0, U_RBR(s0)              # drops 0x33
    lbu a1, U_LSR(s0)
    andi a1, a1, 1
    CHK_EQ(a1, zero, 4)
    j test_pass
    SOC_TAIL

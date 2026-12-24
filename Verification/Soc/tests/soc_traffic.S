# soc_traffic. The background program of the random virtual sequences: memory traffic with cache misses and atomics
# under timer, software and UART interrupts through both PLIC contexts. Received bytes are echoed. It ends when the
# byte 0x04 was received and every interrupt source was served. A reset may restart it at any time, so it writes all
# of its memory before it reads it.
# s0 = timer, s1 = software, s3 = external interrupts, s4 = end byte seen, s5 = exceptions, s6 = passes.
#include "soc.h"
#define BUF_SIZE 4096
#define STEP     16
#define TICKS    64
#define END_BYTE 0x04

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    csrw mie, zero
    la t0, mtrap
    csrw mtvec, t0
    li s0, 0
    li s1, 0
    li s3, 0
    li s4, 0
    li s5, 0
    li s6, 0
    la a0, buf
    li a1, BUF_SIZE + 16
    add a1, a1, a0
1:  sw zero, 0(a0)
    addi a0, a0, 4
    bltu a0, a1, 1b

    li t0, 1
    li t1, PLIC_PRIORITY(UART_IRQ)
    sw t0, 0(t1)
    li t1, PLIC_THRESHOLD(0)
    sw zero, 0(t1)
    li t1, PLIC_THRESHOLD(1)
    sw zero, 0(t1)
    li t1, UART_BASE
    li t0, 0x07
    sb t0, U_FCR(t1)
    sb t0, U_IER(t1)
    li t1, CLINT_MTIMECMP
    sw zero, 4(t1)
    sw zero, 0(t1)
    li t0, 0xA88
    csrw mie, t0
    csrsi mstatus, 8

pass:
    # one PLIC context at a time: the machine line on even passes, the supervisor line on odd passes
    li t0, 1 << UART_IRQ
    li t1, PLIC_ENABLE(0)
    li t2, PLIC_ENABLE(1)
    andi t3, s6, 1
    beqz t3, 1f
    sw zero, 0(t1)
    sw t0, 0(t2)
    j 2f
1:  sw zero, 0(t2)
    sw t0, 0(t1)
2:  li t0, 1
    li t1, CLINT_MSIP
    sw t0, 0(t1)
    la a0, buf
    li a1, BUF_SIZE
    add a1, a1, a0
    la a2, total
3:  lw t0, 0(a0)
    CHK_EQ(t0, s6, 1)              # every pass adds one to each touched word
    addi t0, t0, 1
    sw t0, 0(a0)
    li t1, 1
    amoadd.w zero, t1, (a2)
    addi a0, a0, STEP
    bltu a0, a1, 3b
    addi s6, s6, 1
    beqz s4, pass
    li t0, 4
    bltu s0, t0, pass
    bltu s1, t0, pass
    beqz s3, pass

    csrci mstatus, 8
    la a2, total
    lw t0, 0(a2)
    li t1, BUF_SIZE / STEP
    mul t1, t1, s6
    CHK_EQ(t0, t1, 2)
    CHK_EQ(s5, zero, 3)
    j test_pass

    .balign 4
mtrap:
    csrr t6, mcause
    bgez t6, unexpected
    andi t6, t6, 0x1F
    li t5, 3
    beq t6, t5, soft
    li t5, 7
    beq t6, t5, timer
    li s8, PLIC_CLAIM(0)
    li t5, 11
    beq t6, t5, external
    li s8, PLIC_CLAIM(1)
external:
    addi s3, s3, 1
    lw s9, 0(s8)
    beqz s9, 3f
    li s10, UART_BASE
    lbu t5, U_IIR(s10)
1:  lbu t5, U_LSR(s10)
    andi t5, t5, UART_LSR_DR
    beqz t5, 2f
    lbu t5, U_RBR(s10)
    sb t5, U_THR(s10)
    li t6, END_BYTE
    bne t5, t6, 1b
    li s4, 1
    j 1b
2:  sw s9, 0(s8)
3:  mret
soft:
    addi s1, s1, 1
    li t5, CLINT_MSIP
    sw zero, 0(t5)
    mret
timer:
    addi s0, s0, 1
    li t5, CLINT_MTIME
    lw t6, 0(t5)
    addi t6, t6, TICKS
    li t5, CLINT_MTIMECMP
    li s8, -1
    sw s8, 4(t5)
    sw t6, 0(t5)
    sw zero, 4(t5)
    mret
unexpected:
    addi s5, s5, 1
    FAIL(4)
    SOC_TAIL

    .bss
    .balign 16
buf:    .space BUF_SIZE
total:  .space 16

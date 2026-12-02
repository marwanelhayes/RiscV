# SoC test 2: uart_hello. Init the 16550 (FIFO on, 8N1, divisor via DLAB), check DLL/DLM/SCR/LSR,
# send the string with THRE polling. uart.log must equal uart_hello.expect.
#include "soc.h"
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    li s0, UART_BASE
    li t0, 0x80
    sb t0, U_LCR(s0)               # DLAB = 1
    li t0, 0x5A
    sb t0, U_DLL(s0)
    li t0, 0x03
    sb t0, U_DLM(s0)
    lbu t1, U_DLL(s0)
    li t2, 0x5A
    CHK_EQ(t1, t2, 1)
    lbu t1, U_DLM(s0)
    li t2, 0x03
    CHK_EQ(t1, t2, 2)
    li t0, 1                       # a sane divisor
    sb t0, U_DLL(s0)
    sb zero, U_DLM(s0)
    li t0, 0x03
    sb t0, U_LCR(s0)               # DLAB = 0, 8N1
    lbu t1, U_LCR(s0)
    CHK_EQ(t1, t0, 3)
    li t0, 0x07
    sb t0, U_FCR(s0)               # FIFO enable, clear both
    lbu t1, U_IIR(s0)
    andi t1, t1, 0xC1              # FIFO enabled (11), no interrupt pending (1)
    li t2, 0xC1
    CHK_EQ(t1, t2, 4)
    li t0, 0xA5
    sb t0, U_SCR(s0)
    lbu t1, U_SCR(s0)
    CHK_EQ(t1, t0, 5)
    lbu t1, U_LSR(s0)
    andi t1, t1, 0x61              # TEMT, THRE, no data
    li t2, 0x60
    CHK_EQ(t1, t2, 6)
    la s1, msg
1:  lbu t0, 0(s1)
    beqz t0, 3f
2:  lbu t1, U_LSR(s0)
    andi t1, t1, 0x20              # THRE
    beqz t1, 2b
    sb t0, U_THR(s0)
    addi s1, s1, 1
    j 1b
3:  lbu t1, U_LSR(s0)
    andi t1, t1, 0x60              # drained: TEMT and THRE
    li t2, 0x60
    CHK_EQ(t1, t2, 7)
    j test_pass
    .section .rodata
msg: .asciz "Hello, SoC!\n"
    .text
    SOC_TAIL

# soc_uart_regs. (1) Register values with DLAB = 0 and 1. (2) THR-empty interrupt through PLIC source 10:
# an IIR read clears it, the next THR write re-arms it, no storm after completion. (3) RX
# (soc_uart_regs.rx: 20 bytes 0x30..0x43 with nobody reading, then 0x55): received data outranks
# THR-empty in IIR, the first 16 bytes survive the overflow, and reception continues afterwards.
# Every value is checked here: the lock-step models take device reads from the DUT.
#include "soc.h"

#define RD_CHK(off, val, code) \
    lbu t1, off(s0); \
    li t2, val; \
    CHK_EQ(t1, t2, code)

#define WR(off, val) \
    li t0, val; \
    sb t0, off(s0)

#define LSR_IDLE(code) \
    lbu t1, U_LSR(s0); \
    andi t1, t1, 0x61; \
    li t2, 0x60; \
    CHK_EQ(t1, t2, code)

# MSR reads 0xB0 or 0
#define MSR_CHK(code) \
    lbu t1, U_MSR(s0); \
    beqz t1, 8f; \
    li t2, 0xB0; \
    CHK_EQ(t1, t2, code); \
8:

#define DELAY \
    li t4, 200; \
7:  addi t4, t4, -1; \
    bnez t4, 7b

#define WAIT_MEIP(code) \
    li t4, 2000; \
6:  csrr t1, mip; \
    li t2, 0x800; \
    and t1, t1, t2; \
    bnez t1, 5f; \
    addi t4, t4, -1; \
    bnez t4, 6b; \
    FAIL(code); \
5:

#define CHK_QUIET(code) \
    lw t1, 0(s2); \
    li t2, 1 << UART_IRQ; \
    and t1, t1, t2; \
    CHK_EQ(t1, zero, code); \
    csrr t1, mip; \
    li t2, 0x800; \
    and t1, t1, t2; \
    CHK_EQ(t1, zero, (code) + 1)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s0, UART_BASE

    # DLAB = 0
    WR(U_FCR, 0x07)
    WR(U_LCR, 0x03)
    WR(U_IER, 0x0F)
    RD_CHK(U_IER, 0x0F, 1)
    WR(U_MCR, 0x0B)
    RD_CHK(U_MCR, 0x0B, 2)
    WR(U_SCR, 0xA5)
    RD_CHK(U_SCR, 0xA5, 3)
    WR(U_LCR, 0x1B)
    RD_CHK(U_LCR, 0x1B, 4)
    LSR_IDLE(5)
    MSR_CHK(6)
    WR(U_MSR, 0x5A)
    MSR_CHK(7)

    # DLAB = 1
    WR(U_LCR, 0x9B)
    RD_CHK(U_LCR, 0x9B, 10)
    WR(U_DLL, 0x5A)
    WR(U_DLM, 0x03)
    RD_CHK(U_DLL, 0x5A, 11)
    RD_CHK(U_DLM, 0x03, 12)
    RD_CHK(U_MCR, 0x0B, 13)
    WR(U_MCR, 0x03)
    RD_CHK(U_MCR, 0x03, 14)
    RD_CHK(U_SCR, 0xA5, 15)
    WR(U_SCR, 0x3C)
    RD_CHK(U_SCR, 0x3C, 16)
    LSR_IDLE(17)
    MSR_CHK(18)
    WR(U_FCR, 0x01)
    lbu t1, U_IIR(s0)
    andi t1, t1, 0xC0
    li t2, 0xC0
    CHK_EQ(t1, t2, 19)             # FIFOs enabled

    # back to DLAB = 0: the divisor writes did not touch IER, and the latches keep their values
    WR(U_LCR, 0x03)
    RD_CHK(U_IER, 0x0F, 20)
    RD_CHK(U_MCR, 0x03, 21)
    RD_CHK(U_SCR, 0x3C, 22)
    WR(U_LCR, 0x83)
    RD_CHK(U_DLL, 0x5A, 23)
    RD_CHK(U_DLM, 0x03, 24)
    WR(U_DLL, 0x01)
    WR(U_DLM, 0x00)
    WR(U_LCR, 0x03)
    WR(U_IER, 0x00)

    # THR empty through the PLIC; first drain what IER = 0x0F left pending
    li t0, 1
    li t1, PLIC_PRIORITY(UART_IRQ)
    sw t0, 0(t1)
    li t1, PLIC_THRESHOLD(0)
    sw zero, 0(t1)
    li t0, 1 << UART_IRQ
    li t1, PLIC_ENABLE(0)
    sw t0, 0(t1)
    li s1, PLIC_CLAIM(0)
    li s2, PLIC_PENDING
    li s3, UART_IRQ
    DELAY
    lw t1, 0(s1)
    sw s3, 0(s1)
    DELAY
    CHK_QUIET(30)

    WR(U_IER, 0x02)
    WR(U_THR, 0x61)
    WAIT_MEIP(32)
    lw t1, 0(s2)
    li t2, 1 << UART_IRQ
    and t1, t1, t2
    CHK_EQ(t1, t2, 33)
    lw t1, 0(s1)
    CHK_EQ(t1, s3, 34)
    RD_CHK(U_IIR, 0xC2, 35)        # THR empty
    RD_CHK(U_IIR, 0xC1, 36)        # cleared by that read
    DELAY
    sw s3, 0(s1)
    DELAY
    CHK_QUIET(37)
    DELAY
    CHK_QUIET(39)

    WR(U_THR, 0x62)                # re-arm
    WAIT_MEIP(41)
    lw t1, 0(s1)
    CHK_EQ(t1, s3, 42)
    RD_CHK(U_IIR, 0xC2, 43)
    DELAY
    sw s3, 0(s1)
    DELAY
    CHK_QUIET(44)

    # RX: arm THR empty, let all 20 bytes arrive unread
    WR(U_IER, 0x03)
1:  lbu t1, U_LSR(s0)
    andi t1, t1, 1
    beqz t1, 1b
    li t4, 4000
2:  addi t4, t4, -1
    bnez t4, 2b
    WR(U_THR, 0x63)
    RD_CHK(U_IIR, 0xC4, 50)        # RX data outranks THR empty
    WR(U_IER, 0x00)
    li s4, 0x30
    li s5, 16
3:  lbu t1, U_RBR(s0)
    CHK_EQ(t1, s4, 51)
    addi s4, s4, 1
    addi s5, s5, -1
    bnez s5, 3b
    lbu t1, U_LSR(s0)
    andi t1, t1, 1
    CHK_EQ(t1, zero, 52)           # bytes 17..20 were dropped
    RD_CHK(U_IIR, 0xC1, 53)
    WR(U_IER, 0x03)
    WR(U_THR, 0x64)
    RD_CHK(U_IIR, 0xC2, 54)        # FIFO empty: THR empty is reported
    WR(U_IER, 0x00)

    # reception continues
4:  lbu t1, U_LSR(s0)
    andi t1, t1, 1
    beqz t1, 4b
    RD_CHK(U_RBR, 0x55, 55)
    lbu t1, U_LSR(s0)
    andi t1, t1, 1
    CHK_EQ(t1, zero, 56)
    j test_pass

mtrap:
    FAIL(60)                       # no trap is expected
    SOC_TAIL

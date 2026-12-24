# soc_apb_walk. All ones and all zeros through the APB devices: PLIC enable words (31 sources, bit 0 reads 0),
# UART DLL, DLM, LCR, SCR and MCR with the loopback modem status (16550), stores to finisher offsets other than 0
# (ignored), and on RV64 LD and SD to PLIC and UART. Interrupts stay disabled and every PLIC priority is restored.
#include "soc.h"

#define MCR_LOOP 0x10
#if __riscv_xlen == 64
#define LWU lwu
#else
#define LWU lw
#endif

# the register at base + off reads back v after it is written
#define RW(sreg, off, v, store, load, n) li t0, v; store t0, off(sreg); load t1, off(sreg); CHK_EQ(t1, t0, n)
#define BYTE(off, v, n) li t0, v; sb t0, off(s1); lbu t1, off(s1); CHK_EQ(t1, t0, n)
#define EXPECT(load, addr, v, n) load t1, addr; li t0, v; CHK_EQ(t1, t0, n)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    # PLIC enable words of both contexts
    li s0, PLIC_ENABLE(0)
    li t0, -1
    sw t0, 0(s0)
    sw t0, 0x80(s0)
    li t2, -2                       # bit 0 reads 0
    lw t1, 0(s0)
    CHK_EQ(t1, t2, 1)
    lw t1, 0x80(s0)
    CHK_EQ(t1, t2, 2)
    sw zero, 0(s0)
    sw zero, 0x80(s0)
    EXPECT(lw, 0(s0), 0, 3)
    EXPECT(lw, 0x80(s0), 0, 4)

    # UART: divisor latches, LCR and SCR
    li s1, UART_BASE
    BYTE(U_LCR, 0xFF, 5)
    BYTE(U_DLL, 0xFF, 6)
    BYTE(U_DLM, 0xFF, 7)
    BYTE(U_SCR, 0xFF, 8)

    # loopback: MSR[7:4] follow MCR[3:0]; the delta bits record each change (RI only its trailing edge)
    li t0, MCR_LOOP
    sb t0, U_MCR(s1)
    lbu t1, U_MSR(s1)
    BYTE(U_MCR, 0x3F, 9)
    EXPECT(lbu, U_MSR(s1), 0xFB, 10)
    EXPECT(lbu, U_MSR(s1), 0xF0, 11)
    BYTE(U_MCR, MCR_LOOP, 12)
    EXPECT(lbu, U_MSR(s1), 0x0F, 13)
    BYTE(U_MCR, 0x3F, 14)
    BYTE(U_MCR, MCR_LOOP, 15)

    # one word and, on RV64, one doubleword read of the eight registers: SCR MSR LSR MCR | LCR IIR DLM DLL
    LWU t1, 0(s1)
    li t0, 0xFF01FFFF
    CHK_EQ(t1, t0, 16)
#if __riscv_xlen == 64
    BYTE(U_MCR, 0x3F, 17)           # changes since the last MSR read: every delta, lines high
    ld t1, 0(s1)
    li t0, 0xFFFF603FFF01FFFF
    CHK_EQ(t1, t0, 18)
    li t0, 0x0000000083003412       # SCR 0, MCR 0, LCR 0x83, FCR 0, DLM 0x34, DLL 0x12
    sd t0, 0(s1)
    EXPECT(lbu, U_DLL(s1), 0x12, 19)
    EXPECT(lbu, U_DLM(s1), 0x34, 20)
    EXPECT(lbu, U_LCR(s1), 0x83, 21)
    EXPECT(lbu, U_SCR(s1), 0, 22)
    EXPECT(lbu, U_MCR(s1), 0, 23)
#endif

    BYTE(U_SCR, 0, 24)
    BYTE(U_DLM, 0, 25)
    BYTE(U_DLL, 0, 26)
    BYTE(U_LCR, 0, 27)
    BYTE(U_MCR, 0, 28)

#if __riscv_xlen == 64
    # two PLIC priorities in one SD / LD
    li s0, PLIC_PRIORITY(2)
    RW(s0, 0, 0x0000000700000007, sd, ld, 29)
    EXPECT(lw, 0(s0), 7, 30)
    EXPECT(lw, 4(s0), 7, 31)
    RW(s0, 0, 0, sd, ld, 32)
    li s0, PLIC_ENABLE(0)
    li t0, 0xFFFFFFFF
    sd t0, 0(s0)
    EXPECT(ld, 0(s0), 0xFFFFFFFE, 33)
    sd zero, 0(s0)
    EXPECT(ld, 0(s0), 0, 34)
#endif

    # finisher offsets other than 0 take no command
    li s0, FINISHER_BASE
    li t0, -1
    sw t0, 4(s0)
    sw zero, 4(s0)
    li t0, 0x5555
    sw t0, 8(s0)
    sw zero, 8(s0)
    EXPECT(lw, 4(s0), 0, 35)
    j test_pass
    SOC_TAIL

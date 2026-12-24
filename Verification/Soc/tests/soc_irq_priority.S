# soc_irq_priority. MEI and SEI (UART THRE through PLIC contexts 0 and 1), MSI and MTI (CLINT), SSI and
# STI (mip writes) are all pending with mstatus.MIE = 0; enabling it must take them in the order
# MEI, MSI, MTI, SEI, SSI, STI. Each handler removes only its own source. Then: mip.MEIP is not
# writable, mip.SEIP is written by M, and S can set it neither through mip (illegal) nor through sip.
# The interrupt cause list is at `order`, s6 = entries.
#include "soc.h"
#define ALL_IRQ 0xAAA

# wait until the handled source has left mip (device and clock crossing latency)
#define WAIT_LOW(mask) \
    li t4, 2000; \
6:  csrr t5, mip; \
    li t6, mask; \
    and t5, t5, t6; \
    beqz t5, 7f; \
    addi t4, t4, -1; \
    bnez t4, 6b; \
    FAIL(20); \
7:

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s5, 0
    li s6, 0

    # PLIC source 10 enabled for both contexts
    li t0, 1
    li t1, PLIC_PRIORITY(UART_IRQ)
    sw t0, 0(t1)
    li t1, PLIC_THRESHOLD(0)
    sw zero, 0(t1)
    li t1, PLIC_THRESHOLD(1)
    sw zero, 0(t1)
    li t0, 1 << UART_IRQ
    li t1, PLIC_ENABLE(0)
    sw t0, 0(t1)
    li t1, PLIC_ENABLE(1)
    sw t0, 0(t1)
    # UART THR-empty interrupt, armed by a THR write
    li s0, UART_BASE
    li t0, 0x02
    sb t0, U_IER(s0)
    li t0, 0x21
    sb t0, U_THR(s0)
    # CLINT: msip = 1, mtimecmp = 0
    li t1, CLINT_MSIP
    li t0, 1
    sw t0, 0(t1)
    li t1, CLINT_MTIMECMP
    sw zero, 4(t1)
    sw zero, 0(t1)
    # SSIP and STIP
    csrsi mip, 2
    li t0, 0x20
    csrs mip, t0

    li t0, ALL_IRQ
    csrw mie, t0
    li t4, 2000
1:  csrr t1, mip
    and t1, t1, t0
    beq t1, t0, 2f
    addi t4, t4, -1
    bnez t4, 1b
    FAIL(1)                        # not all six pending
2:  CHK_EQ(s6, zero, 2)            # nothing taken while MIE = 0
    csrsi mstatus, 8
    li t2, 6
    li t3, 2000
3:  beq s6, t2, 4f
    addi t3, t3, -1
    bnez t3, 3b
    FAIL(3)
4:  csrci mstatus, 8
    la s1, order
    lbu t0, 0(s1)
    li t1, 11
    CHK_EQ(t0, t1, 4)
    lbu t0, 1(s1)
    li t1, 3
    CHK_EQ(t0, t1, 5)
    lbu t0, 2(s1)
    li t1, 7
    CHK_EQ(t0, t1, 6)
    lbu t0, 3(s1)
    li t1, 9
    CHK_EQ(t0, t1, 7)
    lbu t0, 4(s1)
    li t1, 1
    CHK_EQ(t0, t1, 8)
    lbu t0, 5(s1)
    li t1, 5
    CHK_EQ(t0, t1, 9)
    CHK_EQ(s5, zero, 10)           # no exception so far

    # mip writers: no external line is high (both PLIC enables are 0)
    csrw mie, zero
    sb zero, U_IER(s0)
    li t2, 0x800
    csrs mip, t2
    csrr t0, mip
    and t0, t0, t2
    CHK_EQ(t0, zero, 11)           # MEIP is read-only
    li t2, 0x200
    csrr t0, mip
    and t0, t0, t2
    CHK_EQ(t0, zero, 12)
    csrs mip, t2
    csrr t0, mip
    and t0, t0, t2
    CHK_EQ(t0, t2, 13)             # M sets SEIP
    csrc mip, t2
    csrr t0, mip
    and t0, t0, t2
    CHK_EQ(t0, zero, 14)           # and clears it

    # S mode: SEI delegated, SIE = 0
    csrw mideleg, t2
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li t0, 0x1800
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    la t0, s_code
    csrw mepc, t0
    mret
s_code:
    csrs mip, t2                   # illegal from S
    csrs sip, t2                   # SEIP is read-only in sip
    ecall
    li t0, 1
    CHK_EQ(s5, t0, 15)
    li t0, 2
    CHK_EQ(s7, t0, 16)
    csrr t0, mip
    and t0, t0, t2
    CHK_EQ(t0, zero, 17)
    j test_pass

# interrupt: log the cause and remove that source; ecall from S: back to M; other exception: count, skip
mtrap:
    csrr t6, mcause
    bgez t6, exception
    andi t6, t6, 0x1F
    li t5, 6
    bge s6, t5, bad                # a seventh interrupt
    la t5, order
    add t5, t5, s6
    sb t6, 0(t5)
    addi s6, s6, 1
    li t5, 11
    beq t6, t5, mei
    li t5, 3
    beq t6, t5, msi
    li t5, 7
    beq t6, t5, mti
    li t5, 9
    beq t6, t5, sei
    li t5, 1
    beq t6, t5, ssi
    li t5, 5
    beq t6, t5, sti
bad:
    FAIL(21)
mei:
    li t5, PLIC_ENABLE(0)
    sw zero, 0(t5)
    WAIT_LOW(0x800)
    mret
msi:
    li t5, CLINT_MSIP
    sw zero, 0(t5)
    WAIT_LOW(0x008)
    mret
mti:
    li t5, CLINT_MTIMECMP
    li t4, -1
    sw t4, 4(t5)
    sw t4, 0(t5)
    WAIT_LOW(0x080)
    mret
sei:
    li t5, PLIC_ENABLE(1)
    sw zero, 0(t5)
    WAIT_LOW(0x200)
    mret
ssi:
    csrci mip, 2
    mret
sti:
    li t5, 0x20
    csrc mip, t5
    mret
exception:
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    li t5, 9
    bne t6, t5, 1f
    li t6, 0x1800
    csrs mstatus, t6               # MPP = M
    mret
1:  mv s7, t6
    addi s5, s5, 1
    mret
    SOC_TAIL

    .data
order: .space 8

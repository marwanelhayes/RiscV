# SoC test 6: plic_uart_rx. The bench injects RX bytes (plic_uart_rx.rx: 0x41 0x42 0x43 0x44 at cycles
# 20000.., see the file). UART IER.ERBFI -> level IRQ -> PLIC source UART_SRC -> MEIP (ctx0) and, with
# MEIP masked, SEIP (ctx1, delegated). Claim returns the source, complete re-arms, the level stays high
# while the FIFO is non-empty (re-pend after complete), threshold masks, claim returns 0 when idle.
# Spike: RX injection is not available (bench-only); with no data the first wait never ends, so this
# test is not run on Spike. The PLIC map is the standard one and is shared.
#include "soc.h"
#define P_PRIO(id)  (PLIC_BASE + 4 * (id))
#define P_PEND      (PLIC_BASE + 0x1000)
#define P_EN0       (PLIC_BASE + 0x2000)
#define P_EN1       (PLIC_BASE + 0x2080)
#define P_THR0      (PLIC_BASE + 0x200000)
#define P_CLM0      (PLIC_BASE + 0x200004)
#define P_THR1      (PLIC_BASE + 0x201000)
#define P_CLM1      (PLIC_BASE + 0x201004)
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li s0, UART_BASE
    li s5, 0
    li s6, 0
    li t0, 0x07
    sb t0, U_FCR(s0)
    li t0, 0x03
    sb t0, U_LCR(s0)
    # PLIC: source priority 3, ctx0 enabled, ctx1 enabled, thresholds 0
    li t0, 3
    li t1, P_PRIO(UART_SRC)
    sw t0, 0(t1)
    li t0, 1 << UART_SRC
    li t1, P_EN0
    sw t0, 0(t1)
    li t1, P_EN1
    sw t0, 0(t1)
    li t1, P_THR0
    sw zero, 0(t1)
    li t1, P_THR1
    sw zero, 0(t1)
    li t1, P_CLM0
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 1)            # idle: claim = 0
    # wait for data (bench injects), polled, IRQ not yet enabled in UART
1:  lbu t0, U_LSR(s0)
    andi t0, t0, 1
    beqz t0, 1b
    li t1, P_PEND
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 2)            # IER = 0: line low, nothing pending
    li t0, 1
    sb t0, U_IER(s0)               # ERBFI
    lw t2, 0(t1)
    li t3, 1 << UART_SRC
    CHK_EQ(t2, t3, 3)              # level high -> pending
    lbu t0, U_IIR(s0)
    andi t0, t0, 0x0F
    li t3, 4
    CHK_EQ(t0, t3, 4)              # RX data available
    # MEIP and SEIP raised; M interrupts still masked
    csrr t0, mip
    li t3, 0x800
    and t4, t0, t3
    CHK_EQ(t4, t3, 5)              # MEIP (ctx0)
    li t3, 0x200
    and t4, t0, t3
    CHK_EQ(t4, t3, 6)              # SEIP (ctx1)
    # Priv §3.1.9: an unrelated mip write must not latch the external SEIP line.
    csrrci t0, mip, 2
    and t4, t0, t3
    CHK_EQ(t4, t3, 24)             # the read still includes the line, check 21 verifies deassertion
    # threshold masks: threshold = 3 (priority 3 not > 3) drops both, 2 raises both
    li t1, P_THR0
    li t0, 3
    sw t0, 0(t1)
    csrr t0, mip
    li t3, 0x800
    and t4, t0, t3
    CHK_EQ(t4, zero, 7)
    li t1, P_THR0
    sw zero, 0(t1)
    csrr t0, mip
    li t3, 0x800
    and t4, t0, t3
    CHK_EQ(t4, t3, 8)
    # take the M interrupt: claim in the handler, read RBR (drops the level for one byte only)
    li t0, 0x800
    csrw mie, t0
    csrsi mstatus, 8
2:  beqz s5, 2b
    csrci mstatus, 8
    MK_INTR(t0, 11)
    CHK_EQ(s1, t0, 9)
    li t3, UART_SRC
    CHK_EQ(s2, t3, 10)             # claimed id
    # handler read the first byte and completed; three bytes remain, so the line is high: re-pend
    li t1, P_PEND
    lw t2, 0(t1)
    li t3, 1 << UART_SRC
    CHK_EQ(t2, t3, 11)
    li t1, P_CLM0
    lw t2, 0(t1)
    li t3, UART_SRC
    CHK_EQ(t2, t3, 12)             # claim again
    li t1, P_CLM0
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 13)           # in flight: no second claim
    li t1, P_PEND
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 14)
    # drain the remaining bytes (3): in flight keeps pending low even though the level is high
    lbu t0, U_RBR(s0)
    li t3, 0x42
    CHK_EQ(t0, t3, 15)
    lbu t0, U_RBR(s0)
    li t3, 0x43
    CHK_EQ(t0, t3, 16)
    lbu t0, U_RBR(s0)
    li t3, 0x44
    CHK_EQ(t0, t3, 17)
    lbu t0, U_LSR(s0)
    andi t0, t0, 1
    CHK_EQ(t0, zero, 18)           # FIFO empty
    li t1, P_CLM0
    li t3, UART_SRC
    sw t3, 0(t1)                   # complete: level is low now, nothing re-pends
    li t1, P_PEND
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 19)
    li t1, P_CLM0
    lw t2, 0(t1)
    CHK_EQ(t2, zero, 20)
    csrr t0, mip
    li t3, 0xA00
    and t4, t0, t3
    CHK_EQ(t4, zero, 21)           # MEIP and SEIP both low
    # second wave (bench injects 0x45 later): supervisor external interrupt through ctx1, delegated
3:  lbu t0, U_LSR(s0)
    andi t0, t0, 1
    beqz t0, 3b
    li t0, 0x200
    csrw mideleg, t0
    csrw mie, t0
    li s6, 0
    li t0, 0x1880
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    la t0, s_code
    csrw mepc, t0
    mret
s_code:
    csrsi sstatus, 2
4:  beqz s6, 4b
    ecall
    MK_INTR(t0, 9)
    CHK_EQ(s1, t0, 22)             # scause supervisor external
    li t3, UART_SRC
    CHK_EQ(s2, t3, 23)             # ctx1 claim id
    j test_pass

# M trap: external interrupt (cause 11): claim ctx0, read the byte, complete; ecall from S: back to M
mtrap:
    csrr t6, mcause
    li t5, 9
    beq t6, t5, 5f
    mv s1, t6
    li t5, P_CLM0
    lw s2, 0(t5)
    lbu t4, U_RBR(s0)
    li t3, 0x41
    bne t4, t3, 6f
    sw s2, 0(t5)                   # complete
    addi s5, s5, 1
    li t3, 0x80
    csrc mstatus, t3               # MPIE = 0: the re-pended line must not trap again
    mret
5:  # S finished: the ecall comes from the S handler path only after SEIP was taken
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    li t6, 0x1800
    csrs mstatus, t6
    mret
6:  FAIL(30)

strap:
    csrr s1, scause
    li t5, P_CLM1
    lw s2, 0(t5)
    lbu t4, U_RBR(s0)
    li t3, 0x45
    bne t4, t3, 6f
    sw s2, 0(t5)
    li s6, 1
    sret
6:  FAIL(31)
    SOC_TAIL

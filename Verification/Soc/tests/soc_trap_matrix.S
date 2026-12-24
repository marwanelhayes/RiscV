# SoC test: trap_matrix. Part 1: every exception cause from every mode that can raise it, first kept in M, then
# delegated with its own medeleg bit. A trap from M stays in M. Part 2: all six interrupts pending at once, with and
# without delegation, in U, S and M, with every enable set, with the global enable of the mode clear and with mie = 0;
# the interrupts must arrive in priority order and a delegated one never in M.
# S and M run at the link address, U runs at an alias 0x4000_0000 lower that has U = 1.
# Fail code: part 1 = 0x1000 + (delegated << 10 | mode << 8 | row << 4 | k), part 2 = 0x2000 + (delegated << 8 | mode << 4 |
# enables), 0x3001 = an interrupt never became pending, 0x3002 = part 3.
# s7 = delegated, s8 = mode, s9 = row pointer or enables, s10 = row, s6 = where M continues after a probe.
#include "soc.h"
#define HOLE     0x00101000
#define UNMAPPED 0xC0000000
#define ALIAS    0x40000000
#define ALL_IRQ  0xAAA
#define S_IRQ    0x222
#define IN_U 1
#define IN_S 2
#define IN_M 8
#define NO_ADDR 0
#define DENIED  1
#define NO_PAGE 2
#define ROWS 13
#define ROW(code, cause, modes, addr) .word (code) - cases, cause, modes, addr
#define SAME(a, b, k) beq a, b, 9f; addi a0, s11, k; j soc_done; 9:

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    csrw mie, zero
    csrw mideleg, zero

    # PMP entry 0 denies the page `denied` to S and U, entry 1 allows everything else
    la t0, denied
    srli t0, t0, 2
    ori t0, t0, 0x1FF
    csrw pmpaddr0, t0
    li t0, -1
    csrw pmpaddr1, t0
    li t0, 0x1F18
    csrw pmpcfg0, t0

    # one large page for S at the link address, one for U at the alias, nothing at UNMAPPED
    la t0, root
    li t1, (DRAM_BASE >> 2) | 0xCF
    li t2, (DRAM_BASE >> 2) | 0xDF
#if __riscv_xlen == 64
    sd t1, 2 * 8(t0)
    sd t2, 1 * 8(t0)
    li t1, 8 << 60
#else
    li t3, 512 * 4
    add t3, t0, t3
    sw t1, 0(t3)
    sw t2, 256 * 4(t0)
    li t1, 1 << 31
#endif
    srli t0, t0, 12
    or t0, t0, t1
    csrw satp, t0
    sfence.vma

    # part 1
    li s7, 0
delegated:
    li s8, 0
mode:
    la s9, table
    li s10, 0
row:
    lw t0, 8(s9)
    srl t0, t0, s8
    andi t0, t0, 1
    beqz t0, next_row
    li s11, 0x1000
    slli t0, s7, 10
    or s11, s11, t0
    slli t0, s8, 8
    or s11, s11, t0
    slli t0, s10, 4
    or s11, s11, t0

    lw a5, 4(s9)
    sll t0, s7, a5
    csrw medeleg, t0
    li a6, 0                        # address offset of the mode
    bnez s8, 1f
    li a6, ALIAS
1:  la a7, crossing
    sub a7, a7, a6
    lw t1, 12(s9)
    li s0, UNMAPPED
    li t2, NO_PAGE
    beq t1, t2, 2f
    li s0, HOLE
    li t2, 3
    beq s8, t2, 2f
    la s0, denied
    sub s0, s0, a6
2:  lw t0, 0(s9)
    la t3, cases
    add t3, t3, t0
    sub t3, t3, a6
    li s1, -1
    li a2, -1
    la s6, probed
    li t0, 0x21800                  # MPRV, MPP
    csrc mstatus, t0
    li t2, 3
    bne s8, t2, 3f
    li t2, NO_PAGE
    bne t1, t2, 4f
    li t0, 0x20800                  # a page fault in M needs MPRV with MPP = S
    csrs mstatus, t0
4:  jr t3
3:  slli t0, s8, 11
    csrs mstatus, t0
    csrw mepc, t3
    mret
probed:
    li t0, 0x20000
    csrc mstatus, t0
    beqz s7, in_m
    li t0, 3
    beq s8, t0, in_m
    SAME(a2, a5, 1)
    j next_row
in_m:
    SAME(s1, a5, 2)
    li t0, -1
    SAME(a2, t0, 3)
next_row:
    addi s9, s9, 16
    addi s10, s10, 1
    li t0, ROWS
    blt s10, t0, row
    addi s8, s8, 1
    li t0, 2
    bne s8, t0, 1f
    li s8, 3
1:  li t0, 3
    ble s8, t0, mode
    addi s7, s7, 1
    li t0, 2
    blt s7, t0, delegated

    # part 2: MTI, MSI, then MEI (UART transmitter empty), then the three software-writable bits
    csrw medeleg, zero
    csrw 0x30A, zero                # menvcfg: STCE = 0, STIP is software-writable
#if __riscv_xlen == 32
    csrw 0x31A, zero
#endif
    li t0, CLINT_MTIMECMP
    sw zero, 4(t0)
    sw zero, 0(t0)
    li t1, 1
    li t0, CLINT_MSIP
    sw t1, 0(t0)
    li t0, PLIC_PRIORITY(UART_IRQ)
    sw t1, 0(t0)
    li t0, PLIC_THRESHOLD(0)
    sw zero, 0(t0)
    li t1, 1 << UART_IRQ
    li t0, PLIC_ENABLE(0)
    sw t1, 0(t0)
    li t0, UART_BASE
    li t1, 0x02
    sb t1, U_IER(t0)
    li t1, 0x21
    sb t1, U_THR(t0)
    li t0, S_IRQ
    csrs mip, t0
    li s11, 0x3000
    li t1, ALL_IRQ
    li t4, 2000
1:  csrr t0, mip
    and t0, t0, t1
    beq t0, t1, 2f
    addi t4, t4, -1
    bnez t4, 1b
    SAME(t0, t1, 1)

2:  li s7, 0
irq_delegated:
    li s8, 0
irq_mode:
    li s9, 0                        # 0: all enabled, 1: MIE and SIE clear, 2: mie = 0
irq_enables:
    li s11, 0x2000
    slli t0, s7, 8
    or s11, s11, t0
    slli t0, s8, 4
    or s11, s11, t0
    or s11, s11, s9

    li t0, 0
    beqz s7, 1f
    li t0, S_IRQ
1:  csrw mideleg, t0
    li t0, 0x19AA                   # MPP, MPIE, SPIE, MIE, SIE
    csrc mstatus, t0
    slli t0, s8, 11
    bnez s9, 2f
    ori t0, t0, 0x82                # MPIE becomes MIE at the MRET
2:  csrs mstatus, t0
    li t0, 2
    li t1, 0
    beq s9, t0, 3f
    li t1, ALL_IRQ
3:  csrw mie, t1

    # expected order in a5, one digit per interrupt: the cause when M took it, the cause - 1 when S took it
    li a5, 0
    beq s9, t0, 5f
    li t0, 3
    bne s8, t0, 4f
    bnez s9, 5f
4:  li a5, 0xB37
    bnez s7, 5f
    li a5, 0xB37915
5:  beqz s7, 7f
    li t0, 2
    beq s9, t0, 7f
    beqz s8, 6f
    li t0, 1
    bne s8, t0, 7f
    bnez s9, 7f
6:  slli a5, a5, 12
    li t0, 0x804
    or a5, a5, t0
7:  li s5, 0
    la s6, irq_probed
    la t0, irq_probe
    bnez s8, 8f
    li t1, ALIAS
    sub t0, t0, t1
8:  csrw mepc, t0
    mret
irq_probed:
    csrw mie, zero
    SAME(s5, a5, 0)
    addi s9, s9, 1
    li t0, 3
    blt s9, t0, irq_enables
    addi s8, s8, 1
    li t0, 2
    bne s8, t0, 1f
    li s8, 3
1:  li t0, 3
    ble s8, t0, irq_mode
    addi s7, s7, 1
    li t0, 2
    blt s7, t0, irq_delegated

    # part 3: back-to-back reads of time give one value or a later one, and a read after a wait a much later one
    li s11, 0x3000
    csrr t0, time
    csrr t1, time
    csrr t2, time
    csrr t3, time
    bltu t1, t0, 2f
    bltu t2, t1, 2f
    bltu t3, t2, 2f
    li t4, 2000
1:  addi t4, t4, -1
    bnez t4, 1b
    csrr t4, time
    addi t3, t3, 16
    bgeu t4, t3, test_pass
2:  SAME(zero, s11, 2)

    .balign 4
cases:
c_fetch:
    jr s0
c_illegal:
    .word 0xFFFFFFFF
c_break:
    ebreak
c_lr:
    lr.w t1, (a7)
c_load:
    lw t1, 0(s0)
c_amo:
    amoadd.w t1, zero, (a7)
c_store:
    sw t1, 0(s0)
c_ecall:
    ecall
    .word 0
irq_probe:
    nop
    ecall

    # exception: record it and go on at s6 in M. Interrupt: append its digit to s5, disable it and return.
    .balign 4
mtrap:
    csrr s1, mcause
    bltz s1, 1f
    jr s6
1:  slli s5, s5, 4
    andi s1, s1, 15
    or s5, s5, s1
    li t0, 1
    sll t0, t0, s1
    csrc mie, t0
    mret

    # exception: record it and enter M with an exception that this row does not delegate
    .balign 4
strap:
    csrr a2, scause
    bltz a2, 1f
    li t0, 9
    beq a2, t0, 2f
    ecall
2:  csrr t0, mstatus
1:  slli s5, s5, 4
    andi a2, a2, 15
    addi t0, a2, -1
    or s5, s5, t0
    li t0, 1
    sll t0, t0, a2
    csrc sie, t0
    sret
    SOC_TAIL

    .section .rodata
    .balign 16
table:
    ROW(c_fetch, 1, IN_U | IN_S | IN_M, DENIED)
    ROW(c_illegal, 2, IN_U | IN_S | IN_M, NO_ADDR)
    ROW(c_break, 3, IN_U | IN_S | IN_M, NO_ADDR)
    ROW(c_lr, 4, IN_U | IN_S | IN_M, NO_ADDR)
    ROW(c_load, 5, IN_U | IN_S | IN_M, DENIED)
    ROW(c_amo, 6, IN_U | IN_S | IN_M, NO_ADDR)
    ROW(c_store, 7, IN_U | IN_S | IN_M, DENIED)
    ROW(c_ecall, 8, IN_U, NO_ADDR)
    ROW(c_ecall, 9, IN_S, NO_ADDR)
    ROW(c_ecall, 11, IN_M, NO_ADDR)
    ROW(c_fetch, 12, IN_U | IN_S, NO_PAGE)
    ROW(c_load, 13, IN_U | IN_S | IN_M, NO_PAGE)
    ROW(c_store, 15, IN_U | IN_S | IN_M, NO_PAGE)

    .data
    .balign 4096
root:
    .zero 4096
denied:
    .zero 4096
    .zero 4094
crossing:                           # a word here crosses a page: a misaligned atomic raises cause 4 or 6
    .zero 2

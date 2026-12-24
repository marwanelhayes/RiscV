# SoC test: irq_matrix. One interrupt source at a time, from the CLINT (MSI, MTI), the PLIC (MEI, SEI: UART
# THR empty) or a software mip bit (SSI, STI, SEI), for target M and S, current mode U, S, M and MIE x SIE.
# Target M: taken in U and S, taken in M only with MIE = 1. Target S: never taken in M, taken in S only with
# SIE = 1, taken in U. A taken interrupt is pending before the xRET, so epc is the first instruction after it.
# Fail code = (row + 1) << 8 | mode << 4 | MIE << 3 | SIE << 2 | k (row 0..10).
# s7 = row, s8 = current mode, s9 = MIE:SIE, s11 = code base.
#include "soc.h"
#define IS(reg, val, k) li t1, val; beq reg, t1, 9f; addi a0, s11, k; j soc_done; 9:
#define SAME(a, b, k) beq a, b, 9f; addi a0, s11, k; j soc_done; 9:
#define FIELD(reg, lsb, mask, k) srli t2, reg, lsb; andi t2, t2, mask
# row: source, cause, target mode, mideleg
#define ROW(src, cause, tgt, dlg) .word src, cause, tgt, dlg
#define SRC_MSI 0
#define SRC_MTI 1
#define SRC_MEI 2
#define SRC_PSEI 3
#define SRC_SEIP 4
#define SRC_SSIP 5
#define SRC_STIP 6
#define ROWS 11

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    csrw 0x30A, zero                # menvcfg: STCE = 0, STIP is software-writable
#if __riscv_xlen == 32
    csrw 0x31A, zero
#endif
    li t0, CLINT_MTIMECMP
    li t1, -1
    sw t1, 4(t0)
    sw t1, 0(t0)
    li t0, PLIC_PRIORITY(UART_IRQ)
    li t1, 1
    sw t1, 0(t0)
    li t0, PLIC_THRESHOLD(0)
    sw zero, 0(t0)
    li t0, PLIC_THRESHOLD(1)
    sw zero, 0(t0)

    li s7, 0
row:
    slli t0, s7, 4
    la s5, table
    add s5, s5, t0
    lw t0, 12(s5)
    csrw mideleg, t0
    addi s11, s7, 1
    slli s11, s11, 8
    li a5, 1
    jal ra, source
    # the source is pending before any enable
    lw t3, 4(s5)
    li t4, 1
    sll t3, t4, t3
    li t4, 2000
1:  csrr t0, mip
    and t0, t0, t3
    bnez t0, 2f
    addi t4, t4, -1
    bnez t4, 1b
    IS(zero, 1, 240)
2:  li s8, 0
modes:
    li s9, 0
ies:
    addi s11, s7, 1
    slli s11, s11, 8
    slli t0, s8, 4
    or s11, s11, t0
    slli t0, s9, 2
    or s11, s11, t0
    li t0, 0x19AA                   # MPP, MPIE, SPIE, MIE, SIE
    csrc mstatus, t0
    slli t0, s8, 11
    andi t1, s9, 2
    slli t1, t1, 6                  # MPIE: becomes MIE at the MRET
    or t0, t0, t1
    andi t1, s9, 1
    slli t1, t1, 1                  # SIE
    or t0, t0, t1
    csrs mstatus, t0
    lw t0, 4(s5)
    li t1, 1
    sll t0, t1, t0
    csrw mie, t0                    # M with MIE = 0: nothing is taken yet
    li s10, 0
    la s6, 8f
    la t0, 7f
    csrw mepc, t0
    mret
7:  nop
    nop
6:  ecall
8:  la s6, unexp
    csrw mie, zero

    # expected: a6 = 1 taken
    lw t0, 8(s5)                    # target
    li t1, 3
    bne t0, t1, 1f
    li a6, 1
    bne s8, t1, 3f
    srli a6, s9, 1
    j 3f
1:  li a6, 0
    beq s8, t1, 3f
    li a6, 1
    beqz s8, 3f
    andi a6, s9, 1
3:  lw a7, 4(s5)                    # cause
    li t0, 1
    slli t0, t0, __riscv_xlen - 1
    or a7, a7, t0
    bnez a6, taken
    # not taken: the ECALL ends the probe
    addi t0, s8, 8
    SAME(s1, t0, 1)
    la t0, 6b
    SAME(s3, t0, 2)
    IS(s10, 0, 3)
    j next
taken:
    lw t0, 8(s5)
    li t1, 3
    bne t0, t1, staken
    SAME(s1, a7, 1)
    la t0, 7b
    SAME(s3, t0, 2)
    IS(s10, 0, 3)
    FIELD(s4, 11, 3, 0)
    SAME(t2, s8, 3)
    FIELD(s4, 7, 1, 0)              # MPIE = old MIE
    srli t0, s9, 1
    SAME(t2, t0, 3)
    j next
staken:
    IS(s10, 1, 1)
    SAME(a2, a7, 1)
    la t0, 7b
    SAME(a3, t0, 2)
    IS(s1, 9, 3)
    FIELD(a4, 8, 1, 0)              # SPP
    SAME(t2, s8, 3)
    FIELD(a4, 5, 1, 0)              # SPIE = old SIE
    andi t0, s9, 1
    SAME(t2, t0, 3)
next:
    addi s9, s9, 1
    li t0, 4
    blt s9, t0, ies
    addi s8, s8, 1
    li t0, 2
    bne s8, t0, 1f
    li s8, 3
1:  li t0, 3
    ble s8, t0, modes

    li a5, 0
    jal ra, source
    lw t3, 4(s5)
    li t4, 1
    sll t3, t4, t3
    li t4, 2000
1:  csrr t0, mip
    and t0, t0, t3
    beqz t0, 2f
    addi t4, t4, -1
    bnez t4, 1b
    addi s11, s7, 1
    slli s11, s11, 8
    IS(zero, 1, 241)
2:  addi s7, s7, 1
    li t0, ROWS
    blt s7, t0, row
    j test_pass

# drive the source of row s5: a5 = 1 assert, 0 remove
source:
    lw t0, 0(s5)
    li t1, SRC_MSI
    bne t0, t1, 1f
    li t0, CLINT_MSIP
    sw a5, 0(t0)
    ret
1:  li t1, SRC_MTI
    bne t0, t1, 1f
    addi t1, a5, -1                 # assert: 0, remove: all ones
    li t0, CLINT_MTIMECMP
    sw t1, 4(t0)
    sw t1, 0(t0)
    ret
1:  li t1, SRC_SEIP
    li t2, 0x200
    beq t0, t1, soft
    li t1, SRC_SSIP
    li t2, 0x2
    beq t0, t1, soft
    li t1, SRC_STIP
    li t2, 0x20
    beq t0, t1, soft
    # PLIC context 0 (MEI) or 1 (SEI), UART THR empty
    li t1, SRC_MEI
    li t2, PLIC_ENABLE(0)
    li t3, PLIC_CLAIM(0)
    beq t0, t1, 1f
    li t2, PLIC_ENABLE(1)
    li t3, PLIC_CLAIM(1)
1:  li t0, UART_BASE
    beqz a5, 1f
    li t1, 1 << UART_IRQ
    sw t1, 0(t2)
    li t1, 0x02
    sb t1, U_IER(t0)
    li t1, 0x21
    sb t1, U_THR(t0)
    ret
1:  sb zero, U_IER(t0)
    lbu t1, U_IIR(t0)
    lw t1, 0(t3)
    beqz t1, 2f
    sw t1, 0(t3)
2:  sw zero, 0(t2)
    ret
soft:
    beqz a5, 1f
    csrs mip, t2
    ret
1:  csrc mip, t2
    ret

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s3, mepc
    csrr s4, mstatus
    jr s6
    .balign 4
strap:
    csrr a2, scause
    csrr a3, sepc
    csrr a4, sstatus
    li s10, 1
    ecall
unexp:
    csrr a0, mcause
    andi a0, a0, 31
    addi a0, a0, 0x7F0
    j soc_done
    SOC_TAIL

    .section .rodata
    .balign 16
table:
    ROW(SRC_MSI, 3, 3, 0)
    ROW(SRC_MTI, 7, 3, 0)
    ROW(SRC_MEI, 11, 3, 0)
    ROW(SRC_PSEI, 9, 3, 0)
    ROW(SRC_PSEI, 9, 1, 0x200)
    ROW(SRC_SEIP, 9, 3, 0)
    ROW(SRC_SEIP, 9, 1, 0x200)
    ROW(SRC_SSIP, 1, 3, 0)
    ROW(SRC_SSIP, 1, 1, 0x2)
    ROW(SRC_STIP, 5, 3, 0)
    ROW(SRC_STIP, 5, 1, 0x20)

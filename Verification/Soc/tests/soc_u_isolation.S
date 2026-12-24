# SoC test: u_isolation. U mode cannot use S or M CSRs, privileged instructions, an S-only page or MMIO that is
# mapped for S only, and none of the attempts changes state. Sv32 / Sv39, DRAM identity is a U page.
# A probe runs instructions in U, then ECALL; every M trap ends the probe: s1 = mcause, s2 = mtval, s3 = mepc.
#include "soc.h"
#define PROBE(...) la s6, 8f; li t0, 0x1800; csrc mstatus, t0; la t0, 7f; csrw mepc, t0; mret; \
    7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)
#if __riscv_xlen == 64
#define LWU lwu
#define IDENT_OFF 16
#define WIN_OFF 24
#define SATP_MODE li t1, 8; slli t1, t1, 60
#else
#define LWU lw
#define IDENT_OFF 0x800
#define WIN_OFF 0xC00
#define SATP_MODE lui t1, 0x80000
#endif
#define PTE(tbl, off, page, flags) la t0, page; srli t0, t0, 2; ori t0, t0, flags; la t1, tbl + off; SREG t0, 0(t1)
#define VA 0xC0000000
# illegal instruction at the probe start: mtval 0 or the instruction, a1 unchanged
#define ILL(n, ...) li a1, 0x5AD; PROBE(__VA_ARGS__); IS(s1, 2, n); la t1, 7b; CHK_EQ(s3, t1, (n) + 1); \
    beqz s2, 5f; LWU t1, 0(s3); CHK_EQ(s2, t1, (n) + 2); 5: IS(a1, 0x5AD, (n) + 3)
# page fault cause c with mtval = addr, a1 unchanged
#define PF(n, c, addr, ...) li s0, addr; li a1, 0x5AD; PROBE(__VA_ARGS__); IS(s1, c, n); CHK_EQ(s2, s0, (n) + 1); \
    la t1, 7b; CHK_EQ(s3, t1, (n) + 2); IS(a1, 0x5AD, (n) + 3)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li a2, -1

    # known state that U must not change
    li s7, 0x5A50
    csrw sscratch, s7
    csrw mscratch, s7
    csrw sepc, s7
    csrw stvec, s7
    csrw mideleg, zero
    csrw medeleg, zero
    csrw mie, zero
    li t0, CLINT_MSIP
    sw zero, 0(t0)
    li t0, CLINT_MTIMECMP
    li t1, 0x5A5A0000
    sw t1, 4(t0)
    sw t1, 0(t0)
    csrr s8, mstatus
    csrr s9, mcounteren

    # every CSR number names an S or M register: read and write are illegal
    .set n, 100
    .irp csr, sstatus, sie, stvec, scounteren, sscratch, sepc, scause, stval, sip, satp, 0x10A, \
        mstatus, misa, medeleg, mideleg, mie, mtvec, mcounteren, mscratch, mepc, mcause, mtval, mip, \
        pmpcfg0, pmpaddr0, mvendorid, marchid, mimpid, mhartid
    ILL(n, csrr a1, \csr)
    .set n, n + 4
    .endr
    .irp csr, sstatus, sie, stvec, scounteren, sscratch, sepc, scause, stval, sip, satp, 0x10A, \
        mstatus, misa, medeleg, mideleg, mie, mtvec, mcounteren, mscratch, mepc, mcause, mtval, mip, \
        pmpcfg0, pmpaddr0
    ILL(n, csrw \csr, a2)
    .set n, n + 4
    .endr
    ILL(400, sret)
    ILL(404, mret)
    ILL(408, sfence.vma)
    ILL(412, sfence.vma a2, a2)
    csrr t2, sscratch
    CHK_EQ(t2, s7, 420)
    csrr t2, mscratch
    CHK_EQ(t2, s7, 421)
    csrr t2, sepc
    CHK_EQ(t2, s7, 422)
    csrr t2, stvec
    CHK_EQ(t2, s7, 423)
    csrr t2, satp
    IS(t2, 0, 424)
    csrr t2, medeleg
    IS(t2, 0, 425)
    csrr t2, mideleg
    IS(t2, 0, 426)
    csrr t2, mie
    IS(t2, 0, 427)
    csrr t2, mcounteren
    CHK_EQ(t2, s9, 428)
    csrr t2, pmpcfg0
    IS(t2, 0x1F, 429)
    csrr t2, mstatus
    li t1, ~0x1880                  # MPP and MPIE belong to the last trap
    and t2, t2, t1
    and t3, s8, t1
    CHK_EQ(t2, t3, 430)

    # WFI in U, TW 0 and 1, nothing pending: illegal instruction, unless it completes
    .set n, 440
    .irp tw, 0, 0x200000
    li t0, 0x200000
    csrc mstatus, t0
    li t0, \tw
    csrs mstatus, t0
    PROBE(wfi)
    li t1, 8
    beq s1, t1, 5f
    IS(s1, 2, n)
    la t1, 7b
    CHK_EQ(s3, t1, n + 1)
5:
    .set n, n + 2
    .endr
    li t0, 0x200000
    csrc mstatus, t0

    # S-only page and S-only MMIO, with the code in a U page
    li t0, 0x20000000 | 0xDF        # DRAM identity: V R W X U A D
    la t1, root + IDENT_OFF
    SREG t0, 0(t1)
    li t0, 0xC7                     # V R W A D, no U
    la t1, root
    SREG t0, 0(t1)                  # 0: finisher (RV64: all I/O below 1 GiB)
#if __riscv_xlen == 32
    li t0, (CLINT_BASE >> 2) | 0xC7
    SREG t0, (CLINT_BASE >> 22) * 4(t1)
    li t0, (PLIC_BASE >> 2) | 0xC7
    SREG t0, (PLIC_BASE >> 22) * 4(t1)
    li t0, (UART_BASE >> 2) | 0xC7
    SREG t0, (UART_BASE >> 22) * 4(t1)
    PTE(root, WIN_OFF, l0, 1)
#else
    PTE(root, WIN_OFF, l1, 1)
    PTE(l1, 0, l0, 1)
#endif
    PTE(l0, 0, spage, 0xCF)         # V R W X A D, no U
    li t0, UART_BASE
    li t1, 0x3C
    sb t1, U_SCR(t0)
    li t0, PLIC_PRIORITY(UART_IRQ)
    li t1, 2
    sw t1, 0(t0)
    la t0, root
    srli t0, t0, 12
    SATP_MODE
    or t0, t0, t1
    csrw satp, t0
    sfence.vma

    PF(500, 13, VA, lw a1, 0(s0))
    PF(504, 15, VA, sw a2, 0(s0))
    PF(508, 15, VA, amoswap.w a1, a2, (s0))
    PF(512, 13, VA, lr.w a1, (s0))
    PF(516, 15, VA, sc.w a1, a2, (s0))
    li s0, VA
    PROBE(jalr ra, 0(s0))
    IS(s1, 12, 520)
    CHK_EQ(s2, s0, 521)
    CHK_EQ(s3, s0, 522)
    # MMIO
    li a3, 1
    PF(530, 15, CLINT_MSIP, sw a3, 0(s0))
    PF(534, 15, CLINT_MTIMECMP, sw zero, 0(s0))
    PF(538, 13, CLINT_MTIME, lw a1, 0(s0))
    PF(542, 13, UART_LSR, lbu a1, 0(s0))
    PF(546, 15, UART_SCR, sb a2, 0(s0))
    PF(550, 15, PLIC_PRIORITY(UART_IRQ), sw zero, 0(s0))
    PF(554, 13, PLIC_CLAIM(0), lw a1, 0(s0))
    # a finisher write from U would end the test with fail code 600
    li a3, (600 << 16) | 0x3333
    PF(560, 15, FINISHER_BASE, sw a3, 0(s0))

    csrw satp, zero
    sfence.vma
    la t0, spage
    lw t2, 0(t0)
    IS(t2, 0x11223344, 570)
    li t0, CLINT_MSIP
    lw t2, 0(t0)
    IS(t2, 0, 571)
    li t0, CLINT_MTIMECMP
    lw t2, 0(t0)
    IS(t2, 0x5A5A0000, 572)
    lw t2, 4(t0)
    IS(t2, 0x5A5A0000, 575)
    li t0, UART_BASE
    lbu t2, U_SCR(t0)
    IS(t2, 0x3C, 573)
    li t0, PLIC_PRIORITY(UART_IRQ)
    lw t2, 0(t0)
    IS(t2, 2, 574)
    j test_pass

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s2, mtval
    csrr s3, mepc
    jr s6
unexp:
    csrr a0, mcause
    addi a0, a0, 1000
    j soc_done
    SOC_TAIL

    .data
    .balign 4096
spage: .word 0x11223344
    .bss
    .balign 4096
root: .skip 4096
l1:   .skip 4096
l0:   .skip 4096

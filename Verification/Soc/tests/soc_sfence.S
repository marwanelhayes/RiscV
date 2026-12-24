# SoC test: sfence. Sv32 / Sv39, ASID 1. SFENCE.VMA ignores the rs2 bits above ASIDLEN and raises no exception for a
# non-canonical rs1. After the PTE of a code page changes and SFENCE.VMA runs, the fetch uses the new page: once for a
# cached ITLB entry, once for a walk that the wrong path after an ECALL started before the trap.
# Window pages: 2 = data (A: 0x11, B: 0x22), 15 = code that ends in ECALL, 16 = code that returns 1 (A) or 2 (B).
#include "soc.h"
#define VA(n) (0xC0000000 + (n) * 0x1000)
#define F_V 0x01
#define F_R 0x02
#define F_W 0x04
#define F_X 0x08
#define AD  0xC0
#if __riscv_xlen == 64
#define WIN_OFF 24
#define IDENT_OFF 16
#define SATP_MODE li t1, 8; slli t1, t1, 60
#define ASID_LSB 44
#define ASID_MASK 0xFFFF
#define ODD_VA(r, n) li r, 1; slli r, r, 50; li t1, VA(n); or r, r, t1
#else
#define WIN_OFF 0xC00
#define IDENT_OFF 0x800
#define SATP_MODE lui t1, 0x80000
#define ASID_LSB 22
#define ASID_MASK 0x1FF
#define ODD_VA(r, n) li r, VA(n)
#endif
#define PTE(n, page, flags) la t0, page; srli t0, t0, 2; ori t0, t0, flags; la t1, l0 + (n) * REGB; SREG t0, 0(t1)
#define SMODE li t0, 0x1800; csrc mstatus, t0; li t0, 0x800; csrs mstatus, t0
# enter S at the address in reg; the next ECALL returns to label 8
#define GO(reg) la s6, 8f; SMODE; csrw mepc, reg; mret
#define BACK(n) 8: la s6, unexp; li t1, 9; CHK_EQ(s1, t1, n)
# M load with MPRV = 1, MPP = S
#define LOAD_S(rd) li t0, 0x1800; csrc mstatus, t0; li t0, 0x20800; csrs mstatus, t0; lw rd, 0(s0); \
    li t0, 0x20000; csrc mstatus, t0
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)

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

    li t0, 0x20000000 | F_V | F_R | F_W | F_X | AD
    la t1, root + IDENT_OFF
    SREG t0, 0(t1)
#if __riscv_xlen == 64
    la t0, l1; srli t0, t0, 2; ori t0, t0, F_V; la t1, root + WIN_OFF; SREG t0, 0(t1)
    la t0, l0; srli t0, t0, 2; ori t0, t0, F_V; la t1, l1; SREG t0, 0(t1)
#else
    la t0, l0; srli t0, t0, 2; ori t0, t0, F_V; la t1, root + WIN_OFF; SREG t0, 0(t1)
#endif
    PTE(2, da, F_V | F_R | F_W | AD)
    PTE(15, xpage, F_V | F_X | AD)
    PTE(16, ya, F_V | F_X | AD)
    la t0, root; srli t0, t0, 12; SATP_MODE; or t0, t0, t1; csrw satp, t0

    # s7 = the implemented ASID bits, s8 = ASID 1 with every rs2 bit above ASIDLEN set
    li t2, ASID_MASK
    slli t2, t2, ASID_LSB
    csrs satp, t2
    csrr s7, satp
    csrc satp, t2
    and s7, s7, t2
    srli s7, s7, ASID_LSB
    CHK_NE(s7, zero, 1)
    not s8, s7
    ori s8, s8, 1
    li t2, 1
    slli t2, t2, ASID_LSB
    csrs satp, t2
    sfence.vma

    # rs2 bits above ASIDLEN: the data entry of ASID 1 is flushed, with and without rs1
    li s0, VA(2)
    LOAD_S(a1)
    IS(a1, 0x11, 10)
    PTE(2, db, F_V | F_R | F_W | AD)
    sfence.vma x0, s8
    LOAD_S(a1)
    IS(a1, 0x22, 11)
    PTE(2, da, F_V | F_R | F_W | AD)
    sfence.vma s0, s8
    LOAD_S(a1)
    IS(a1, 0x11, 12)

    # non-canonical rs1: no exception in M or S
    ODD_VA(s9, 2)
    sfence.vma s9, x0
    sfence.vma s9, s8
    la t2, 7f
    GO(t2)
7:  sfence.vma s9, x0
    sfence.vma s9, s8
    ecall
    BACK(20)

    # cached ITLB entry of page 16
    li s0, VA(16)
    li a0, 0
    la t2, 7f
    GO(t2)
7:  jalr ra, 0(s0)
    ecall
    BACK(30)
    IS(a0, 1, 31)
    PTE(16, yb, F_V | F_X | AD)
    sfence.vma
    li a0, 0
    la t2, 7f
    GO(t2)
7:  jalr ra, 0(s0)
    ecall
    BACK(32)
    IS(a0, 2, 33)

    # walk of page 16 started behind the ECALL at the end of page 15; FENCE.I empties the D-cache so the walk is slow
    PTE(16, ya, F_V | F_X | AD)
    sfence.vma
    li s0, VA(15) + 4092
    fence.i
    GO(s0)
8:  PTE(16, yb, F_V | F_X | AD)
    sfence.vma
    la s6, unexp
    li t1, 9
    CHK_EQ(s1, t1, 40)
    li a0, 0
    la ra, 7f
    li t2, VA(16)
    GO(t2)
7:  ecall
    BACK(41)
    IS(a0, 2, 42)
    csrw satp, zero
    sfence.vma
    j test_pass

    .balign 4
mtrap:
    csrr s1, mcause
    jr s6
unexp:
    csrr a0, mcause
    addi a0, a0, 1000
    j soc_done
    SOC_TAIL

    .data
    .balign 4096
xpage: .skip 4092
    ecall
ya: li a0, 1
    ret
    .balign 4096
yb: li a0, 2
    ret
    .balign 4096
da: .word 0x11
    .balign 4096
db: .word 0x22
    .bss
    .balign 4096
root: .skip 4096
l1:   .skip 4096
l0:   .skip 4096

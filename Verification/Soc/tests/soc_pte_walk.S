# soc_pte_walk (Sv32 / Sv39). Leaf PTEs with an all-ones PPN point above every device: load, store and fetch take
# the access fault of their type with the virtual address in mtval. A DRAM leaf translates again afterwards. The
# same pages are used with an all-ones ASID and ASID 0, at the first and the last index of one table, each switch
# followed by SFENCE.VMA with rs2 != x0. A PPN of 0 faults too. M mode writes satp with an all-ones and a zero PPN.
# Data accesses run in M with MPRV = 1 and MPP = S; fetches run in S from the faulting or the DRAM page.
#include "soc.h"

#define V_ 0x01
#define R_ 0x02
#define W_ 0x04
#define X_ 0x08
#define A_ 0x40
#define D_ 0x80
#define LEAF (V_ | R_ | W_ | X_ | A_ | D_)
#define MPP_S 0x800
#define MPRV 0x20000
#define WORD 0x11223344

#if __riscv_xlen == 64
#define MODE (8 << 60)
#define ASIDS 0xFFFF
#define ASID_SHIFT 44
#define PPNS 0xFFFFFFFFFFF
#define PTE_ONES (0x003FFFFFFFFFFC00 | LEAF)
#define VA_LOW 0x400000
#define VA_TOP 0x5FF000
#else
#define MODE 0x80000000
#define ASIDS 0x1FF
#define ASID_SHIFT 22
#define PPNS 0x3FFFFF
#define PTE_ONES (0xFFFFFC00 | LEAF)
#define VA_LOW 0x400000
#define VA_TOP 0x7FF000
#endif

#define VA_ZERO 0x401000

# tbl[idx] = the PTE of the page or table at the symbol, with flags
#define PTE(tbl, idx, sym, flags) la t0, sym; srli t0, t0, 2; ori t0, t0, flags; la t1, tbl + (idx) * REGB; \
    SREG t0, 0(t1)
# satp with the root table and the ASID, then a fence that names an ASID
#define SATP(asid) la t0, root; srli t0, t0, 12; li t1, MODE | ((asid) << ASID_SHIFT); or t0, t0, t1; \
    csrw satp, t0; li t1, ASIDS; sfence.vma zero, t1
# one data access as S: expected trap count, cause and mtval
#define AS_S(...) li t0, MPRV | MPP_S; csrw mstatus, t0; __VA_ARGS__; csrw mstatus, zero
# the access at va faults with cause c
#define DFAULT(c, va, n, ...) li s1, 0; li a0, va; AS_S(__VA_ARGS__); li t0, c; CHK_EQ(s1, t0, n); \
    CHK_EQ(s2, a0, (n) + 1)
# fetch at va as S: the trap has cause c, mepc = va and mtval = tv
#define FETCH(va, c, tv, n) li s1, 0; li a0, va; la s4, 8f; li t0, MPP_S; csrw mstatus, t0; csrw mepc, a0; mret; \
    8: csrw mstatus, zero; li t0, c; CHK_EQ(s1, t0, n); CHK_EQ(s3, a0, (n) + 1); li t0, tv; CHK_EQ(s2, t0, (n) + 2)
# top page faults on load, store and fetch; low page loads the word and runs its ECALL
#define ROUND(n) DFAULT(5, VA_TOP, n, lw a1, 0(a0)); DFAULT(7, VA_TOP, (n) + 2, sw a1, 0(a0)); \
    FETCH(VA_TOP, 1, VA_TOP, (n) + 4); li a1, 0; li a0, VA_LOW + 4; AS_S(lw a1, 0(a0)); li t0, WORD; \
    CHK_EQ(a1, t0, (n) + 7); FETCH(VA_LOW, 9, 0, (n) + 8)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s5, 0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0

#if __riscv_xlen == 64
    PTE(root, 0, l1, V_)
    PTE(l1, 2, l0, V_)
#else
    PTE(root, 1, l0, V_)
#endif
    PTE(l0, 0, page, LEAF)
    li t0, LEAF                     # PPN 0: nothing lives at physical page 0
    la t1, l0 + REGB
    SREG t0, 0(t1)
    li t0, PTE_ONES
    la t1, l0 + 4096 - REGB
    SREG t0, 0(t1)
    fence

    SATP(ASIDS)
    ROUND(1)
    SATP(0)
    ROUND(20)
    SATP(ASIDS)
    ROUND(40)
    li t0, 12                       # per round: three faults and one ECALL
    CHK_EQ(s5, t0, 60)
    # physical address bit 31 clear, set and clear again through the instruction TLB
    FETCH(VA_ZERO, 1, VA_ZERO, 63)
    FETCH(VA_TOP, 1, VA_TOP, 66)
    FETCH(VA_ZERO, 1, VA_ZERO, 69)

    # satp with every PPN bit and with none, in M
    li a0, MODE | PPNS
    csrw satp, a0
    csrr a1, satp
    CHK_EQ(a1, a0, 61)
    li a0, MODE
    csrw satp, a0
    csrr a1, satp
    CHK_EQ(a1, a0, 62)
    csrw satp, zero
    sfence.vma
    j test_pass

# every trap records mcause, mtval and mepc; a data fault skips the instruction, any other trap goes on at s4 in M
    .balign 4
mtrap:
    csrr s1, mcause
    csrr s2, mtval
    csrr s3, mepc
    addi s5, s5, 1
    li t6, 5
    beq s1, t6, 1f
    li t6, 7
    beq s1, t6, 1f
    li t6, 0x1800
    csrs mstatus, t6
    csrw mepc, s4
    mret
1:  addi t6, s3, 4
    csrw mepc, t6
    mret
    SOC_TAIL

    .section .data
    .balign 4096
root:   .space 4096
#if __riscv_xlen == 64
l1:     .space 4096
#endif
l0:     .space 4096
page:   ecall
        .word WORD
        .balign 4096

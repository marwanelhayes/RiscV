# SoC test: mxr_fetch. Sv32 / Sv39. Loads from execute-only pages with MXR 0 and 1 (S mode and MPRV), MXR gives
# no store or fetch permission, S never fetches from a U page, and MPRV does not change instruction fetch.
# A probe runs instructions in a mode, then ECALL; every M trap ends the probe: s1 = mcause, s2 = mtval, s3 = mepc.
# Window pages (all on one physical page holding two `ret`): +0 X, +0x1000 X U, +0x2000 R, +0x3000 R X U.
#include "soc.h"
#define PROBE(m, ...) la s6, 8f; li t0, 0x1800; csrc mstatus, t0; li t0, (m) << 11; csrs mstatus, t0; \
    la t0, 7f; csrw mepc, t0; mret; 7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define IS(reg, val, n) li t1, val; CHK_EQ(reg, t1, n)
#define VA(n) (0xC0000000 + (n) * 0x1000)
#define RET 0x00008067
#define SUM 0x40000
#define MXR 0x80000
#define F_V 0x01
#define F_R 0x02
#define F_W 0x04
#define F_X 0x08
#define F_U 0x10
#define AD  0xC0
#if __riscv_xlen == 64
#define WIN_OFF 24
#define IDENT_OFF 16
#define SATP_MODE li t1, 8; slli t1, t1, 60
#else
#define WIN_OFF 0xC00
#define IDENT_OFF 0x800
#define SATP_MODE lui t1, 0x80000
#endif
#define PTE(tbl, off, page, flags) la t0, page; srli t0, t0, 2; ori t0, t0, flags; la t1, tbl + off; SREG t0, 0(t1)
#define SATP(tbl) la t0, tbl; srli t0, t0, 12; SATP_MODE; or t0, t0, t1; csrw satp, t0; sfence.vma
#define MS(clr, set) li t0, clr; csrc mstatus, t0; li t0, set; csrs mstatus, t0
# load in mode m from VA(page) succeeds with the page word
#define LOAD_OK(m, page, n) li s0, VA(page); li a1, 0; PROBE(m, lw a1, 0(s0)); IS(s1, 8 + (m), n); IS(a1, RET, (n) + 1)
# the probed access faults with cause c at VA(page); a1 keeps its value
#define FAULT(m, page, c, n, ...) li s0, VA(page); li a1, 0x5AD; PROBE(m, __VA_ARGS__); IS(s1, c, n); \
    CHK_EQ(s2, s0, (n) + 1); la t1, 7b; CHK_EQ(s3, t1, (n) + 2); IS(a1, 0x5AD, (n) + 3)
# the fetch at VA(page) in S faults: mepc = mtval = the address
#define FFAULT(page, n) li s0, VA(page); PROBE(1, jalr ra, 0(s0)); IS(s1, 12, n); CHK_EQ(s2, s0, (n) + 1); \
    CHK_EQ(s3, s0, (n) + 2)
# M load with MPRV = 1, MPP = m: no fault
#define MLOAD_OK(m, page, n) li s0, VA(page); li a1, 0; li s1, 0; MS(0x1800, 0x20000 | ((m) << 11)); \
    lw a1, 0(s0); MS(0x20000, 0); IS(s1, 0, n); IS(a1, RET, (n) + 1)
# M load with MPRV = 1, MPP = m: load page fault
#define MLOAD_FAULT(m, page, n) li s0, VA(page); li a1, 0x5AD; MS(0x1800, 0x20000 | ((m) << 11)); la s6, 2f; \
1:  lw a1, 0(s0); 2: MS(0x20000, 0); la s6, unexp; IS(s1, 13, n); CHK_EQ(s2, s0, (n) + 1); la t1, 1b; \
    CHK_EQ(s3, t1, (n) + 2); IS(a1, 0x5AD, (n) + 3)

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

    # root: DRAM identity (S, RWX) and the window; root2: the window only
    li t0, 0x20000000 | F_V | F_R | F_W | F_X | AD
    la t1, root + IDENT_OFF
    SREG t0, 0(t1)
#if __riscv_xlen == 64
    PTE(root, WIN_OFF, l1, F_V)
    PTE(root2, WIN_OFF, l1, F_V)
    PTE(l1, 0, l0, F_V)
#else
    PTE(root, WIN_OFF, l0, F_V)
    PTE(root2, WIN_OFF, l0, F_V)
#endif
    PTE(l0, 0, page, F_V | F_X | AD)
    PTE(l0, REGB, page, F_V | F_X | F_U | AD)
    PTE(l0, 2 * REGB, page, F_V | F_R | AD)
    PTE(l0, 3 * REGB, page, F_V | F_R | F_X | F_U | AD)
    SATP(root)

    # MXR = 0: the execute-only pages cannot be read
    MS(MXR | SUM, 0)
    FAULT(1, 0, 13, 10, lw a1, 0(s0))
    LOAD_OK(1, 2, 14)
    MS(0, SUM)
    FAULT(1, 1, 13, 16, lw a1, 0(s0))
    MLOAD_FAULT(1, 0, 20)
    MLOAD_FAULT(0, 1, 24)
    # MXR = 1: they can
    MS(SUM, MXR)
    LOAD_OK(1, 0, 30)
    MLOAD_OK(1, 0, 32)
    MLOAD_OK(0, 1, 34)
    FAULT(1, 1, 13, 36, lw a1, 0(s0))           # U page without SUM
    MS(0, SUM)
    LOAD_OK(1, 1, 40)
    MLOAD_OK(1, 1, 42)
    # MXR gives no store permission and no fetch permission
    li a2, -1
    FAULT(1, 0, 15, 44, sw a2, 0(s0))
    FAULT(1, 0, 15, 48, amoswap.w a1, a2, (s0))
    la t0, page
    lw t2, 0(t0)
    IS(t2, RET, 52)
    FFAULT(2, 53)

    # S fetch: an X page runs, a U page faults for every SUM and MXR
    MS(SUM | MXR, 0)
    li s0, VA(0)
    PROBE(1, jalr ra, 0(s0))
    IS(s1, 9, 56)
    FFAULT(3, 60)
    FFAULT(1, 63)
    MS(0, SUM)
    FFAULT(3, 66)
    FFAULT(1, 69)
    MS(0, MXR)
    FFAULT(3, 72)
    FFAULT(1, 75)
    MS(SUM, 0)
    FFAULT(3, 78)

    # MPRV = 1 with no translation for the code: M keeps fetching from physical addresses
    MS(SUM | MXR, 0)
    SATP(root2)
    li s1, 0
    li a1, 0
    li s0, VA(2)
    MS(0x1800, 0x20800)             # MPRV, MPP = S
    lw a1, 0(s0)                    # translated: MPRV is in effect
    MS(0x20000, 0)
    IS(s1, 0, 90)
    IS(a1, RET, 91)
    # a jump to a mapped X page with MPRV = 1 fetches the untranslated address: a hole, access fault
    li s0, VA(0)
    la s6, 1f
    MS(0x1800, 0x20800)
    jalr ra, 0(s0)
1:  MS(0x20000, 0)
    la s6, unexp
    IS(s1, 1, 92)
    CHK_EQ(s2, s0, 93)
    CHK_EQ(s3, s0, 94)
    li s1, 0
    la s6, unexp
    MS(0x1800, 0x20000)             # MPRV, MPP = U: the code is no U page either
    nop
    MS(0x20000, 0)
    IS(s1, 0, 95)
    csrw satp, zero
    sfence.vma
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
page:  ret
       ret
    .bss
    .balign 4096
root:  .skip 4096
root2: .skip 4096
l1:    .skip 4096
l0:    .skip 4096

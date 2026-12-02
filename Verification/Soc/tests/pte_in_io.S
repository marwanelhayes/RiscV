# SoC test 8: pte_in_io. satp points the root page table at the finisher page (0x100000, an I/O page:
# reads return 0, no side effect). The PTE fetch hits an uncacheable I/O address, so the walk raises
# an access fault of the ORIGINAL access type: load 5, store 7, AMO 7, fetch 1 (never a page fault 12/13/15).
# Loads/stores/AMOs use MPRV (MPP = S) from M mode; the fetch case sret-style mrets to S at a virtual pc.
# mtval = the virtual address. Spike: validated (walk outside RAM is an access fault there).
#include "soc.h"
#define VA 0x40000000
#if __riscv_xlen == 64
#define SATP_ON  li t0, 8; slli t0, t0, 60; li t1, FIN_BASE >> 12; or t0, t0, t1; csrw satp, t0   # Sv39
#else
#define SATP_ON  lui t0, 0x80000; li t1, FIN_BASE >> 12; or t0, t0, t1; csrw satp, t0                # Sv32
#endif
#define MPRV_S   li t0, 0x20800; csrs mstatus, t0; li t0, 0x1000; csrc mstatus, t0                  # MPRV = 1, MPP = S (01)
#define MPRV_OFF li t0, 0x20000; csrc mstatus, t0
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap_skip
    csrw mtvec, t0
    li s5, 0
    li s0, VA
    SATP_ON
    sfence.vma
    # load
    MPRV_S
    lw t1, 0(s0)
    MPRV_OFF
    li t0, 1
    CHK_EQ(s5, t0, 1)
    li t0, 5
    CHK_EQ(s1, t0, 2)
    CHK_EQ(s2, s0, 3)
    # store
    li s5, 0
    MPRV_S
    sw t1, 0(s0)
    MPRV_OFF
    li t0, 1
    CHK_EQ(s5, t0, 4)
    li t0, 7
    CHK_EQ(s1, t0, 5)
    CHK_EQ(s2, s0, 6)
    # AMO
    li s5, 0
    MPRV_S
    amoadd.w t1, t1, (s0)
    MPRV_OFF
    li t0, 1
    CHK_EQ(s5, t0, 7)
    li t0, 7
    CHK_EQ(s1, t0, 8)
    CHK_EQ(s2, s0, 9)
    # fetch: mret to S at VA
    la t0, ftrap
    csrw mtvec, t0
    li s5, 0
    li t0, 0x1800
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    la ra, back
    li t0, VA
    csrw mepc, t0
    mret
back:
    li t0, 1
    CHK_EQ(s5, t0, 10)
    li t0, 1
    CHK_EQ(s1, t0, 11)
    li t0, VA
    CHK_EQ(s2, t0, 12)
    j test_pass

ftrap:
    csrr s1, mcause
    csrr s2, mtval
    addi s5, s5, 1
    li t6, 0x1800
    csrs mstatus, t6               # MPP = M
    csrw mepc, ra
    mret
    M_TRAP_SKIP
    SOC_TAIL

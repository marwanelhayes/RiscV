# soc_addr_walk. A two-instruction routine is copied to DRAM_BASE + 2^k (k = 15..25) and entered with MRET; each
# copy must run once. Lines at a high and then a low address are written back by FENCE.I and reserved by LR. On
# RV64, S mode fetches through an Sv39 gigapage at a VA with bits 18 and 19 set and at one with them clear.
#include "soc.h"
#define HIGH (DRAM_BASE + 0x03FE0000)
#define MPP_M 0x1800
#define MPP_S 0x800
#define S_HIGH (DRAM_BASE + 0x000C0000)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0

    # copy the routine to every offset
    lw t1, routine
    lw t2, routine + 4
    li s0, 1 << 15
    li s1, 1 << 26
    li s2, DRAM_BASE
1:  add t0, s2, s0
    sw t1, 0(t0)
    sw t2, 4(t0)
    slli s0, s0, 1
    bne s0, s1, 1b
    fence.i

    # enter each copy with MRET: mepc holds the high address
    li a1, 0
    li s0, 1 << 15
2:  add t0, s2, s0
    csrw mepc, t0
    csrr t3, mepc
    CHK_EQ(t3, t0, 1)
    li t0, MPP_M
    csrs mstatus, t0
    la ra, 3f
    mret
3:  slli s0, s0, 1
    bne s0, s1, 2b
    li t0, 11
    CHK_EQ(a1, t0, 2)

    # write back a high line, then a low one
    li s0, HIGH
    li t1, 0x5A5A5A5A
    sw t1, 0(s0)
    fence.i
    la s3, word
    li t2, 0x3C3C3C3C
    sw t2, 0(s3)
    fence.i
    lw t3, 0(s0)
    CHK_EQ(t3, t1, 3)

    # reserve a high word, then a low one; only the last reservation lets the SC succeed
    lr.w t3, (s0)
    CHK_EQ(t3, t1, 4)
    lr.w t3, (s3)
    CHK_EQ(t3, t2, 5)
    sc.w t4, t2, (s3)
    CHK_EQ(t4, zero, 6)

#if __riscv_xlen == 64
    li s0, S_HIGH
    li t1, 0x00000073               # ecall
    sw t1, 0(s0)
    fence.i
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li t0, (DRAM_BASE >> 2) | 0xCF  # leaf V R W X A D
    la t1, root
    sd t0, 16(t1)                   # VPN[2] of DRAM_BASE
    srli t1, t1, 12
    li t0, 8 << 60
    or t1, t1, t0
    csrw satp, t1
    sfence.vma
    mv a0, s0
    jal ra, in_s
    CHK_EQ(s4, a0, 7)
    sfence.vma
    la a0, s_low
    jal ra, in_s
    CHK_EQ(s4, a0, 8)
    csrw satp, zero
    sfence.vma
#endif
    j test_pass

#if __riscv_xlen == 64
# run the ECALL at a0 in S mode; s4 = its address
in_s:
    mv s6, ra
    li t0, MPP_M
    csrc mstatus, t0
    li t0, MPP_S
    csrs mstatus, t0
    csrw mepc, a0
    mret
#endif

# only the ECALL from S is expected: back to the caller in M
    .balign 4
mtrap:
    csrr t6, mcause
    li t5, 9
    beq t6, t5, 1f
    FAIL(9)
1:  csrr s4, mepc
    li t6, MPP_M
    csrs mstatus, t6
    csrw mepc, s6
    mret

routine:
    addi a1, a1, 1
    ret

    .balign 4096
s_low:
    ecall

    SOC_TAIL

    .section .data
    .balign 4096
word:   .word 0
#if __riscv_xlen == 64
    .balign 4096
root:   .space 4096
#endif

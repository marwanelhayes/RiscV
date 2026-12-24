# SoC test 7: mmio_faults (M mode; PMA applies in every mode). Each case checks mcause, mtval and that
# the trap happened exactly once:
#   fetch from UART -> 1, AMO to CLINT -> 7, LR to CLINT -> 5, store to ROM -> 7,
#   load from an I/O hole -> 5 (bus DECERR), store to an I/O hole -> 7, load above DRAM -> 5,
#   misaligned load from UART -> 5 (I/O is not split), misaligned loads from every I/O device -> 5,
#   misaligned stores to every I/O device -> 7 with no device register changed,
#   misaligned LR and AMO past the end of a PLIC page -> 5 and 7, misaligned LR past the end of the ROM -> 5,
#   misaligned plain loads and stores past the end of the ROM or DRAM -> 5 and 7.
# I/O hole = 0x00101000 (inside [IoBase, IoLimit), no device, DECERR); above DRAM = 0x84000000.
# Spike: LR/ROM-store/hole/above-DRAM/fetch behave per spec. AMO to CLINT: stock Spike performs the
# MMIO access (no fault); checked on the bench only (SPIKE_STANDALONE skips it). The misaligned
# UART load is checked on the bench only too (SPIKE_STANDALONE skips it).
#include "soc.h"
# one misaligned access at addr: exactly one trap, mcause = cause, mtval = addr
#define MIS(op, addr, cause, n) li s0, addr; li s5, 0; op t2, 0(s0); li t0, 1; CHK_EQ(s5, t0, n); li t0, cause; \
    CHK_EQ(s1, t0, (n) + 1); CHK_EQ(s2, s0, (n) + 2)
# one access at addr whose bytes from bad on fault: exactly one trap, mcause = cause, mtval = bad
#define MIS_END(op, addr, bad, cause, n) li s0, addr; li s5, 0; op t2, 0(s0); li t0, 1; CHK_EQ(s5, t0, n); \
    li t0, cause; CHK_EQ(s1, t0, (n) + 1); li t0, bad; CHK_EQ(s2, t0, (n) + 2)
#define HOLE   0x00101000
#define DRAM_END 0x84000000
#define ABOVE  DRAM_END
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap_skip
    csrw mtvec, t0
    li s5, 0
    li s7, DRAM_BASE
    # sentinel in DRAM, checked at the end (a faulting store must not reach memory)
    la s8, sentinel
    li t0, 0x5A5A5A5A
    sw t0, 0(s8)

    # 8: LR to CLINT -> 5
    li s0, CLINT_BASE
    li s5, 0
    lr.w t1, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 1)
    li t0, 5
    CHK_EQ(s1, t0, 2)
    CHK_EQ(s2, s0, 3)

#ifndef SPIKE_STANDALONE
    # AMO to CLINT msip -> 7
    li s5, 0
    li t2, 1
    amoadd.w t1, t2, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 4)
    li t0, 7
    CHK_EQ(s1, t0, 5)
    CHK_EQ(s2, s0, 6)
    lw t1, MSIP(s0)
    CHK_EQ(t1, zero, 7)            # the AMO did not write
#endif

    # store to ROM -> 7
    li s0, ROM_BASE
    li s5, 0
    li t2, 0x1234
    sw t2, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 8)
    li t0, 7
    CHK_EQ(s1, t0, 9)
    CHK_EQ(s2, s0, 10)

    # load from an I/O hole -> 5
    li s0, HOLE
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 11)
    li t0, 5
    CHK_EQ(s1, t0, 12)
    CHK_EQ(s2, s0, 13)

    # store to an I/O hole -> 7
    li s5, 0
    sw t2, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 14)
    li t0, 7
    CHK_EQ(s1, t0, 15)
    CHK_EQ(s2, s0, 16)

    # load above DRAM -> 5
    li s0, ABOVE
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 17)
    li t0, 5
    CHK_EQ(s1, t0, 18)
    CHK_EQ(s2, s0, 19)

    # fetch from UART -> 1 (mepc = mtval = target; ra = return address left by jalr)
    la t0, ftrap
    csrw mtvec, t0
    li s5, 0
    li s0, UART_BASE
    jalr ra, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 20)
    li t0, 1
    CHK_EQ(s1, t0, 21)
    CHK_EQ(s2, s0, 22)
    CHK_EQ(s3, s0, 23)             # mepc

    # misaligned load from UART -> 5 (never split: the access has side effects)
#ifndef SPIKE_STANDALONE
    la t0, mtrap_skip
    csrw mtvec, t0
    li s0, UART_BASE
    addi s0, s0, 1
    li s5, 0
    lw t1, 0(s0)
    li t0, 1
    CHK_EQ(s5, t0, 24)
    li t0, 5
    CHK_EQ(s1, t0, 25)
    CHK_EQ(s2, s0, 26)

    # misaligned LR past the end of a PLIC page -> 5 (I/O gives the access fault, not address-misaligned)
    li s0, 0x0C000FFE
    li s5, 0
    lr.w t1, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 28)
    li t0, 5
    CHK_EQ(s1, t0, 29)
    CHK_EQ(s2, s0, 30)

    # misaligned AMO past the end of a PLIC page -> 7
    li s0, 0x0C000FFE
    li s5, 0
    amoadd.w t1, x0, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 31)
    li t0, 7
    CHK_EQ(s1, t0, 32)
    CHK_EQ(s2, s0, 33)

    # misaligned LR past the end of the ROM -> 5
    li s0, 0x1FFE
    li s5, 0
    lr.w t1, (s0)
    li t0, 1
    CHK_EQ(s5, t0, 34)
    li t0, 5
    CHK_EQ(s1, t0, 35)
    CHK_EQ(s2, s0, 36)
#endif

    # misaligned plain loads to every I/O device -> 5
    la t0, mtrap_skip
    csrw mtvec, t0
#ifndef SPIKE_STANDALONE
    MIS(lh, UART_BASE + 1, 5, 40)
    MIS(lw, UART_BASE + 2, 5, 43)
    MIS(lh, CLINT_BASE + 1, 5, 46)
    MIS(lw, CLINT_BASE + 2, 5, 49)
    MIS(lw, PLIC_BASE + 6, 5, 52)
    MIS(lh, PLIC_BASE + 5, 5, 55)
    MIS(lw, FIN_BASE + 2, 5, 58)
    MIS(lh, FIN_BASE + 1, 5, 61)
#if __riscv_xlen == 64
    MIS(ld, CLINT_BASE + MTIMECMP + 4, 5, 64)
#endif

    # misaligned plain stores to every I/O device -> 7, and no device register changes
    li s9, UART_BASE + U_IER
    lbu s10, 0(s9)
    li s11, CLINT_BASE + MTIMECMP
    lw a2, 0(s11)
    li a3, PLIC_BASE + 4
    lw a4, 0(a3)
    li t2, 0x3333
    MIS(sh, UART_BASE + 1, 7, 70)
    MIS(sw, UART_BASE + 2, 7, 73)
    MIS(sh, CLINT_BASE + 1, 7, 76)
    MIS(sw, CLINT_BASE + 2, 7, 79)
    MIS(sw, CLINT_BASE + MTIMECMP + 2, 7, 82)
    MIS(sw, PLIC_BASE + 6, 7, 85)
    MIS(sh, PLIC_BASE + 5, 7, 88)
    MIS(sw, FIN_BASE + 2, 7, 91)
    MIS(sh, FIN_BASE + 1, 7, 94)
#if __riscv_xlen == 64
    MIS(sd, CLINT_BASE + MTIMECMP + 4, 7, 97)
#endif
    lbu t1, 0(s9)
    CHK_EQ(t1, s10, 100)
    lw t1, 0(s11)
    CHK_EQ(t1, a2, 101)
    lw t1, 0(a3)
    CHK_EQ(t1, a4, 102)
    li t1, CLINT_BASE
    lw t1, MSIP(t1)
    CHK_EQ(t1, zero, 103)
#endif

    # plain accesses that start inside a memory region and end past it: 5 or 7, mtval = first byte past the region
    MIS_END(lw, ROM_BASE + 0xFFE, ROM_BASE + 0x1000, 5, 110)
    MIS_END(lw, DRAM_END - 2, DRAM_END, 5, 113)
    MIS_END(sw, DRAM_END - 2, DRAM_END, 7, 116)
#if __riscv_xlen == 64
    MIS_END(ld, DRAM_END - 4, DRAM_END, 5, 119)
    MIS_END(sd, DRAM_END - 4, DRAM_END, 7, 122)
#endif

    lw t1, 0(s8)
    li t0, 0x5A5A5A5A
    CHK_EQ(t1, t0, 27)
    j test_pass

ftrap:
    csrr s1, mcause
    csrr s2, mtval
    csrr s3, mepc
    addi s5, s5, 1
    csrw mepc, ra
    mret
    M_TRAP_SKIP
    SOC_TAIL
    .data
    .balign 8
sentinel: .word 0

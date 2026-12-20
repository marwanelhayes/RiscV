# Directed B6.1 test. Every expected trap checks mcause, mtval and mepc. The
# handler returns to M at the supplied continuation. Every other trap fails.
# tohost = 1 means pass; an odd value > 1 identifies the failed check.
#define N li t3, (((__COUNTER__ + 1) << 1) | 1)
#define EQ(a, b) N; bne a, b, fail
#define READ_EQ(csr, n) csrr t0, csr; li t1, n; EQ(t0, t1)
#define CFG0(n) li t0, n; csrw pmpcfg0, t0
#define ARM(cause, addr, epc, resume) N; li s1, cause; mv s2, addr; la s3, epc; la s4, resume
#define FAULT(cause, addr, ...) ARM(cause, addr, 1f, 2f); 1: __VA_ARGS__; j fail; 2:
#define MPRV_U li t0, 0x20000; csrw mstatus, t0
#define LOAD_OK(offset, value) MPRV_U; lw t2, offset(s0); csrw mstatus, zero; li t1, value; EQ(t2, t1)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    li s1, -1
    la t0, mtrap
    csrw mtvec, t0
    la s0, words
    READ_EQ(pmpcfg0, 0x1f)
    READ_EQ(pmpcfg2, 0)
#if __riscv_xlen == 64
    READ_EQ(pmpaddr0, 0x3fffffffffffff)
    FAULT(2, zero, csrr t0, 0x3a1)
#else
    READ_EQ(pmpaddr0, -1)
    READ_EQ(pmpcfg1, 0)
    READ_EQ(pmpcfg3, 0)
#endif
    .irp i,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
        READ_EQ((0x3b0+\i), 0)
    .endr
    # Reserved cfg bits and W without R read as zero; G=0 preserves NA4.
    CFG0(0x76)
    READ_EQ(pmpcfg0, 0x14)
    li t2, -1
    csrw pmpaddr0, t2
#if __riscv_xlen == 64
    READ_EQ(pmpaddr0, 0x3fffffffffffff)
#else
    READ_EQ(pmpaddr0, -1)
#endif
    .irp i,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,61,62,63
        csrw (0x3b0+\i), t2
        READ_EQ((0x3b0+\i), 0)
    .endr
    csrw 0x3a4, t2
    READ_EQ(0x3a4, 0)

    # All OFF. M reads successfully; MPRV=U can still fetch, but its load faults.
    CFG0(0)
    lw t0, 0(s0)
    li t1, 11
    EQ(t0, t1)
    MPRV_U
    FAULT(5, s0, lw t0, 0(s0))

    # Actual S and U both fault fetching an address with no matching entry.
    la t1, blocked
    ARM(1, t1, blocked, 3f)
    li t0, 0x800
    csrw mstatus, t0
    csrw mepc, t1
    mret
3:  la t1, blocked
    ARM(1, t1, blocked, 3f)
    csrw mstatus, zero
    csrw mepc, t1
    mret

    # TOR entry 0 starts at zero; the top is excluded. Entry 1 has reversed bounds.
3:  addi t0, s0, 4
    srli t0, t0, 2
    csrw pmpaddr0, t0
    srli t0, s0, 2
    csrw pmpaddr1, t0
    CFG0(0x0909)
    LOAD_OK(0, 11)
    addi t1, s0, 4
    MPRV_U
    FAULT(5, t1, lw t2, 0(t1))

    # A read-only 8-byte NAPOT covers two words, including its second granule.
    srli t0, s0, 2
    csrw pmpaddr0, t0
    CFG0(0x19)
    LOAD_OK(0, 11)
    LOAD_OK(4, 22)
    addi t1, s0, 8
    MPRV_U
    FAULT(5, t1, lw t2, 0(t1))
    addi t1, s0, -4
    MPRV_U
    FAULT(5, t1, lw t2, 0(t1))

    # Priv §3.7.1: the 8-byte NAPOT mask is built per entry, so every entry must cover both words.
    .irp i,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
        csrw pmpcfg0, zero
        csrw pmpcfg2, zero
#if __riscv_xlen != 64
        csrw pmpcfg1, zero
        csrw pmpcfg3, zero
#endif
        # Priv §3.7.1: every implemented pmpaddr bit is writable while the entry is unlocked.
        li t0, -1
        csrw (0x3b0+\i), t0
#if __riscv_xlen == 64
        READ_EQ((0x3b0+\i), 0x3fffffffffffff)
#else
        READ_EQ((0x3b0+\i), -1)
#endif
        csrw (0x3b0+\i), zero
        READ_EQ((0x3b0+\i), 0)
        # Priv §3.7.1: a NAPOT region based at 0 covers real memory for every entry.
#if __riscv_xlen == 64
        li t0, (1 << 37) - 1
#else
        li t0, (1 << 31) - 1
#endif
        csrw (0x3b0+\i), t0
#if __riscv_xlen == 64
        li t0, (0x19 << (8*((\i)%8)))
        csrw (0x3a0+2*((\i)/8)), t0
#else
        li t0, (0x19 << (8*((\i)%4)))
        csrw (0x3a0+(\i)/4), t0
#endif
        LOAD_OK(0, 11)
#if __riscv_xlen == 64
        li t0, (1 << 51) - 1
        csrw (0x3b0+\i), t0
        LOAD_OK(0, 11)
        # Priv §3.7.1: a high NAPOT region must not alias the low 128 KiB of RAM.
        .irp bit,34,49,53
            li t0, (1 << \bit) | 0x3fff
            csrw (0x3b0+\i), t0
            MPRV_U
            FAULT(5, s0, lw t2, 0(s0))
        .endr
#endif
        csrw pmpcfg0, zero
        csrw pmpcfg2, zero
#if __riscv_xlen != 64
        csrw pmpcfg1, zero
        csrw pmpcfg3, zero
#endif
        srli t0, s0, 2
        csrw (0x3b0+\i), t0
#if __riscv_xlen == 64
        li t0, (0x19 << (8*((\i)%8)))
        csrw (0x3a0+2*((\i)/8)), t0
#else
        li t0, (0x19 << (8*((\i)%4)))
        csrw (0x3a0+(\i)/4), t0
#endif
        LOAD_OK(0, 11)
        LOAD_OK(4, 22)
        addi t1, s0, 8
        MPRV_U
        FAULT(5, t1, lw t2, 0(t1))
    .endr
    csrw pmpcfg0, zero
    csrw pmpcfg2, zero
#if __riscv_xlen != 64
    csrw pmpcfg1, zero
    csrw pmpcfg3, zero
#endif
    srli t0, s0, 2
    csrw pmpaddr0, t0

    # Only the highest implemented entry permits reads: validates cfg bank/byte selection.
    li t0, -1
    csrw pmpaddr15, t0
#if __riscv_xlen == 64
    li t0, 0x1f00000000000000
    csrw pmpcfg2, t0
#else
    li t0, 0x1f000000
    csrw pmpcfg3, t0
#endif
    CFG0(0x10)                    # NA4 entry 0 denies word 0; it wins over entry 15
    LOAD_OK(4, 22)
    MPRV_U
    FAULT(5, s0, lw t2, 0(s0))
    MPRV_U
    FAULT(5, s0, lr.w t2, (s0))
    MPRV_U
    FAULT(7, s0, sc.w t2, zero, (s0))
    MPRV_U
    FAULT(7, s0, sw zero, 0(s0))
    MPRV_U
    FAULT(7, s0, amoswap.w t2, zero, (s0))
    lw t0, 0(s0)
    li t1, 11                     # no faulting store or atomic changed RAM
    EQ(t0, t1)

#if __riscv_xlen == 64
    CFG0(0x17)                    # NA4 RWX: half of LD is still a partial match in M
    FAULT(5, s0, ld t2, 0(s0))
#endif

    # U executes the jump under the RWX background, but its target lacks X.
    la t1, blocked
    srli t0, t1, 2
    csrw pmpaddr0, t0
    CFG0(0x11)
    ARM(1, t1, blocked, 3f)
    la t0, user_jump
    csrw mepc, t0
    csrw mstatus, zero
    mret
user_jump:
    jr t1
blocked:
    j fail

    # Lock entry 1 as read-only TOR over words[0]. Writes to its lower bound
    # (entry 0's address), upper bound, and cfg byte must all be ignored.
3:  srli t4, s0, 2
    csrw pmpaddr0, t4
    addi t5, t4, 1
    csrw pmpaddr1, t5
    # Writes to locked bounds must also preserve unrelated PMP addresses.
    li t0, -1
    csrw pmpaddr12, t0
    CFG0(0x8900)
    csrw pmpcfg0, zero
    csrw pmpaddr0, zero
    csrw pmpaddr1, zero
    READ_EQ(pmpcfg0, 0x8900)
#if __riscv_xlen == 64
    READ_EQ(pmpaddr12, 0x3fffffffffffff)
#else
    READ_EQ(pmpaddr12, -1)
#endif
    csrr t0, pmpaddr0
    EQ(t0, t4)
    csrr t0, pmpaddr1
    EQ(t0, t5)
    FAULT(7, s0, sw zero, 0(s0))
    lw t0, 0(s0)
    li t1, 11
    EQ(t0, t1)

    # Lock entry 2 as NA4 with X clear on the instruction immediately after CSRW.
    la t1, next_fetch
    srli t0, t1, 2
    csrw pmpaddr2, t0
    li t0, 0x908900
    ARM(1, t1, next_fetch, pass)
    csrw pmpcfg0, t0
next_fetch:
    j fail

pass:
    li t3, 1
fail:
    csrw mstatus, zero
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

mtrap:
    csrr t0, mcause
    bne t0, s1, fail
    csrr t0, mtval
    bne t0, s2, fail
    csrr t0, mepc
    bne t0, s3, fail
    li s1, -1
    li t0, 0x1800                  # resume in M, with MPRV clear
    csrw mstatus, t0
    csrw mepc, s4
    mret

    .section .tohost, "aw", @progbits
    .balign 8
    .globl tohost
tohost:
    .8byte 0

    .section .data
    .balign 16
words:
    .word 11, 22, 33, 44

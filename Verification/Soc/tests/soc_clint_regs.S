# soc_clint_regs. (1) Offsets between the CLINT registers read 0 and ignore writes. (2) The time CSR
# agrees with mtime. (3) mtime advances once per four clocks (the bench drives rtc_i at clk / 4).
# (4) time never decreases across a low-word carry. (5) time is readable in S and U.
# (6) The upper word of mtime holds all ones and zero. (7) Byte loads at offsets 1-3 of msip and mtimecmp, byte store at offset 1 of mtimecmp.
# Device and counter values are checked here: the lock-step models take them from the DUT.
#include "soc.h"

#define GAP(off, code) \
    li s0, CLINT_BASE + off; \
    lw t1, 0(s0); \
    CHK_EQ(t1, zero, code); \
    sw s1, 0(s0); \
    lw t1, 0(s0); \
    CHK_EQ(t1, zero, code)

#if __riscv_xlen == 64
#define LWU lwu
#define GAP_D(off, code) \
    li s0, CLINT_BASE + off; \
    sd s1, 0(s0); \
    ld t1, 0(s0); \
    CHK_EQ(t1, zero, code)
#define RDTIME64(rd) csrr rd, time
#else
#define LWU lw
# rd = low word, t6 = high word, consistent
#define RDTIME64(rd) \
6:  csrr t6, timeh; \
    csrr rd, time; \
    csrr t5, timeh; \
    bne t5, t6, 6b
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s1, -1
    li s8, CLINT_BASE + MTIMECMP
    li s9, CLINT_BASE + MTIME

    GAP(0x0004, 1)
    GAP(0x0008, 2)
    GAP(0x3FFC, 3)
    GAP(0x4008, 4)
    GAP(0x400C, 5)
    GAP(0x8000, 6)
    GAP(0xBFF0, 7)
    GAP(0xBFF4, 8)
    GAP(0xC000, 9)
    GAP(0xFFFC, 10)
#if __riscv_xlen == 64
    GAP_D(0x0008, 11)
    GAP_D(0x4008, 12)
    GAP_D(0xC000, 13)
#endif
    # no register changed
    li t0, CLINT_MSIP
    lw t1, 0(t0)
    CHK_EQ(t1, zero, 14)
    lw t1, 0(s8)
    CHK_EQ(t1, s1, 15)
    lw t1, 4(s8)
    CHK_EQ(t1, s1, 16)
    lw t1, 4(s9)
    CHK_EQ(t1, zero, 17)
    lw t1, 0(s9)
    li t0, 0x100000
    bltu t1, t0, 1f
    FAIL(18)
1:  csrr t1, mip
    andi t1, t1, 0x88
    CHK_EQ(t1, zero, 19)

    # mtime, time, mtime are ordered, and time never goes backwards
    li s2, 32
    li s3, 0
2:  lw t1, 0(s9)
    csrr t2, time
    lw t3, 0(s9)
    bltu t2, t1, 3f
    bltu t3, t2, 3f
    bltu t2, s3, 3f
    mv s3, t2
    addi s2, s2, -1
    bnez s2, 2b
    j 4f
3:  FAIL(20)
4:
    # rate: clocks = 4 * ticks, within 32 clocks over the loop
    .balign 16
    csrr s4, cycle
    csrr s5, time
    li t4, 5000
5:  addi t4, t4, -1
    bnez t4, 5b
    .balign 16
    csrr s6, cycle
    csrr s7, time
    sub s6, s6, s4
    sub s7, s7, s5
    slli s7, s7, 2
    sub t1, s6, s7
    addi t1, t1, 32
    li t0, 65
    bltu t1, t0, 1f
    FAIL(21)
1:
    # carry: mtime = 0x0000_0000_FFFF_FF00, then follow time to 0x1_0000_0040
    sw zero, 4(s9)
    li t0, 0xFFFFFF00
    sw t0, 0(s9)
    LWU t1, 0(s9)
    bgeu t1, t0, 1f
    FAIL(22)
1:  li s2, 0                        # previous low word (RV64: previous time)
    li s3, 0                        # previous high word
    li s4, 1000                     # iteration bound
#if __riscv_xlen == 64
    li s5, 0x100000040
2:  RDTIME64(t1)
    bltu t1, s2, 4f
    mv s2, t1
    addi s4, s4, -1
    beqz s4, 4f
    bltu t1, s5, 2b
#else
    li s5, 0x40
2:  RDTIME64(t1)
    bltu t6, s3, 4f
    bne t6, s3, 3f
    bltu t1, s2, 4f
3:  mv s2, t1
    mv s3, t6
    addi s4, s4, -1
    beqz s4, 4f
    beqz s3, 2b
    bltu s2, s5, 2b
#endif
    j 5f
4:  FAIL(23)
5:  lw t1, 4(s9)
    li t0, 1
    CHK_EQ(t1, t0, 24)

    # upper word of mtime: all ones, then zero; mtimecmp is all ones, so no timer interrupt
    li t0, -1
    sw t0, 4(s9)
    lw t1, 4(s9)
    CHK_EQ(t1, t0, 28)
    csrr t1, mip
    andi t1, t1, 0x80
    CHK_EQ(t1, zero, 29)
    sw zero, 4(s9)
    lw t1, 4(s9)
    CHK_EQ(t1, zero, 30)

    # byte loads at offsets 1-3: msip reads 0
    li s0, CLINT_MSIP
    lbu t1, 1(s0)
    CHK_EQ(t1, zero, 31)
    lbu t1, 2(s0)
    CHK_EQ(t1, zero, 32)
    lbu t1, 3(s0)
    CHK_EQ(t1, zero, 33)

    # byte loads at offsets 1-3 of mtimecmp (all ones), then a byte store at offset 1 that changes only that byte
    li t0, 0xFF
    lbu t1, 1(s8)
    CHK_EQ(t1, t0, 34)
    lbu t1, 2(s8)
    CHK_EQ(t1, t0, 35)
    lbu t1, 3(s8)
    CHK_EQ(t1, t0, 36)
    sb zero, 1(s8)
    lw t1, 0(s8)
    li t0, -0xFF01                 # 0xFFFF00FF, sign-extended
    CHK_EQ(t1, t0, 37)

    # time in S and U
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li t0, 2
    csrw mcounteren, t0             # TM = 1
    csrw scounteren, t0
    csrr s6, time
    li t0, 0x800                    # MPP = S
    jal ra, to_mode
    csrr t1, time
    csrr t2, time
    ecall
    bltu t1, s6, 1f
    bltu t2, t1, 1f
    li t0, 0                        # MPP = U
    jal ra, to_mode
    csrr t1, time
    csrr t3, time
    ecall
    bltu t1, t2, 1f
    bltu t3, t1, 1f
    j test_pass
1:  FAIL(26)

to_mode:
    li t4, 0x1800
    csrc mstatus, t4
    csrs mstatus, t0
    csrw mepc, ra
    mret

# ecall from U (8) or S (9): back to M at the next instruction; any other trap fails
mtrap:
    csrr t6, mcause
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    li t5, 8
    beq t6, t5, 1f
    li t5, 9
    beq t6, t5, 1f
    FAIL(27)
1:  li t6, 0x1800
    csrs mstatus, t6                # MPP = M
    mret
    SOC_TAIL

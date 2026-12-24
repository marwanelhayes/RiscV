# Directed test: counter edges.
#   - time never decreases (run first, while the RV32 low half may still roll over)
#   - instret counts each retired instruction once; a trapping instruction (ECALL and EBREAK included)
#     and an interrupted one are not counted
#   - a write to minstret(h) replaces that instruction's increment; instret is read-only
#   - minstret and mcycle are 64 bits: RV32 carry into the high half, wrap at 2^64
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The handler reads minstret first (s2), records mcause/mepc in s1/s3 and skips the trapping instruction
# (an interrupt clears SSIP instead). Every trap is taken in M.

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
# a < 1000, unsigned: a cycle count shortly after a known value
#define SMALL(a) N; li t4, 1000; bgeu a, t4, fail
# the instruction traps with cause and only the first CSRR retires before the handler
#define NOCOUNT(cause, ...) li s1, 0; csrr s4, minstret; __VA_ARGS__; li t4, cause; EQ(s1, t4); \
    sub t4, s2, s4; li t5, 1; EQ(t4, t5)
#define NOPS8 nop; nop; nop; nop; nop; nop; nop; nop

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0

    # time is monotonic
    li s4, 200
    N
#if __riscv_xlen == 64
    rdtime s2
1:  rdtime s3
    bltu s3, s2, fail
    mv s2, s3
#else
    li s2, 0                    # previous high
    li s3, 0                    # previous low
1:  rdtimeh s5
    rdtime s6
    rdtimeh s7
    bne s5, s7, 1b
    bltu s5, s2, fail
    bne s5, s2, 2f
    bltu s6, s3, fail
2:  mv s2, s5
    mv s3, s6
#endif
    addi s4, s4, -1
    bnez s4, 1b

    # one count per retired instruction
    csrr a0, instret
    NOPS8
    csrr a1, instret
    sub a1, a1, a0
    li t4, 9
    EQ(a1, t4)
    la a2, word
    li a3, 7
    csrr a0, instret
    lw t0, 0(a2)
    mul t1, a3, a3
    div t2, t1, a3
    sw t2, 0(a2)
    beq zero, zero, 1f
    j fail                      # skipped: must not count
1:  fence
    csrr a1, minstret
    sub a1, a1, a0
    li t4, 7
    EQ(a1, t4)

    # trapping instructions do not count
    li a1, 0x20000              # first address past RAM
    NOCOUNT(2, .word 0)
    NOCOUNT(11, ecall)
    NOCOUNT(3, ebreak)
    NOCOUNT(5, lw t0, 0(a1))
    NOCOUNT(7, sw zero, 0(a1))
    NOCOUNT(2, csrw instret, zero)

    # an interrupted instruction does not count: CSRR and CSRSI retire, the NOP is interrupted
    csrwi mie, 2
    csrwi mip, 2
    li s1, 0
    csrr s4, minstret
    csrsi mstatus, 8
7:  nop
    csrci mstatus, 8
    csrw mie, zero
    li t4, 1
    slli t4, t4, __riscv_xlen - 1
    ori t4, t4, 1
    EQ(s1, t4)
    la t4, 7b
    EQ(s3, t4)
    sub t4, s2, s4
    li t5, 2
    EQ(t4, t5)

    # a write replaces the increment
    li t0, 0x100
    csrw minstret, t0
    csrr a0, minstret
    csrr a1, instret
    EQ(a0, t0)
    li t4, 0x101
    EQ(a1, t4)
    csrw minstret, t0
    csrrsi a0, minstret, 5
    csrr a1, minstret
    EQ(a0, t0)
    li t4, 0x105
    EQ(a1, t4)
    li t1, 0x107
    csrw minstret, t1
    csrrci a0, minstret, 7
    csrr a1, minstret
    EQ(a0, t1)
    EQ(a1, t0)

    # 64-bit minstret
#if __riscv_xlen == 32
    csrw minstret, t0
    csrwi minstreth, 3          # the high-half write suppresses the increment too
    csrr a0, minstret
    csrr a1, minstreth
    EQ(a0, t0)
    li t4, 3
    EQ(a1, t4)
    li t1, -1
    csrwi minstreth, 0
    csrw minstret, t1
    nop                         # 0x0_FFFFFFFF -> 0x1_00000000
    csrr a0, instret
    csrr a1, instreth
    EQ(a0, zero)
    li t4, 1
    EQ(a1, t4)
    csrw minstreth, t1
    csrw minstret, t1
    csrr a0, minstret           # 2^64 - 1, then wraps
    csrr a1, minstreth
    EQ(a0, t1)
    EQ(a1, zero)
#else
    li t1, -1
    csrw minstret, t1
    csrr a0, minstret           # 2^64 - 1, then wraps
    csrr a1, instret
    EQ(a0, t1)
    EQ(a1, zero)
#endif

    # 64-bit mcycle
    li t0, 0x1000000
    csrw mcycle, t0
    csrr a0, mcycle
    sub a0, a0, t0
    SMALL(a0)
    li t1, -1
#if __riscv_xlen == 32
    csrwi mcycleh, 0
    csrw mcycle, t1
    NOPS8
    csrr a0, cycleh
    csrr a1, cycle
    li t4, 1
    EQ(a0, t4)
    SMALL(a1)
    csrw mcycleh, t1
    csrw mcycle, t1
    NOPS8
    csrr a0, mcycleh
    csrr a1, mcycle
    EQ(a0, zero)
    SMALL(a1)
#else
    csrw mcycle, t1
    NOPS8
    csrr a0, cycle
    SMALL(a0)
#endif

    li t3, 1
fail:
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

    .balign 4
mtrap:
    csrr s2, minstret
    csrr s1, mcause
    csrr s3, mepc
    bltz s1, mirq
    addi t0, s3, 4
    csrw mepc, t0
    mret
mirq:
    csrci mip, 2
    mret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

    .section .data
    .balign 4
word:
    .word 49

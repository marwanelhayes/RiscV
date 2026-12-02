# Directed B5.M test: physical addresses outside RAM [0, 128 KiB) raise access faults instead of
# wrapping. The last word of RAM works; fetch, load, store, AMO, LR and SC at 0x20000 and at the
# top of the address space (RV32 0xFFFFFFF0, RV64 1 << 63) give causes 1/5/7/7/5/7 with mtval =
# the address; an SC outside RAM faults whether or not a reservation exists. Ends with a store
# to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The M handler records mcause/mtval in s1/s3; a trap skips the instruction, except a fetch
# fault, which resumes at s6 (the link of the JALR that left RAM).

#define N li t3, ((__COUNTER__) << 1) | 1
# run the instructions at address t1, expect cause and mtval = t1
#define ACC(cause, ...) li s1, 0; li s3, 0; __VA_ARGS__; N; li t0, cause; bne s1, t0, fail; N; bne s3, t1, fail
# every access kind at the address in t1
#define ALL_KINDS \
    ACC(5, lw t2, 0(t1)); \
    ACC(7, sw zero, 0(t1)); \
    ACC(7, amoadd.w t2, zero, (t1)); \
    ACC(5, lr.w t2, (t1)); \
    ACC(7, sc.w t2, zero, (t1)); \
    ACC(7, li t0, 0x1FFFC; lr.w t2, (t0); sc.w t2, zero, (t1)); \
    ACC(1, jalr s6, 0(t1))

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0

    # The last word of RAM loads and stores fine
    li t1, 0x1FFFC
    li t2, 0x12345678
    sw t2, 0(t1)
    lw t0, 0(t1)
    N
    bne t0, t2, fail

    li t1, 0x20000
    ALL_KINDS
#if __riscv_xlen == 32
    li t1, 0xFFFFFFF0
#else
    li t1, 1
    slli t1, t1, 63
#endif
    ALL_KINDS

    li t3, 1
fail:
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

mtrap:
    csrr s1, mcause
    csrr s3, mtval
    li t0, 1
    beq s1, t0, 1f
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
1:  csrw mepc, s6
    mret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

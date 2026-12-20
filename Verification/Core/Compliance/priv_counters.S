# Directed test: mcountinhibit (Priv §3.1.12). The register is WARL with zero its only legal value: it reads 0,
# a write of any value is ignored, and mcycle/minstret keep counting. Its address 0x320 is a machine-level
# read/write CSR (Priv §2.1, Table "Allocation of RISC-V CSR address ranges"), so S and U accesses raise an
# illegal-instruction exception (cause 2).
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The M handler (mtrap) records mcause in s1 and skips the trapping instruction (ECALL from S/U returns to M).

#define MPP   0x1800
#define MPIE  0x80
#define MCINH 0x320

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define NE(a, b) N; beq a, b, fail
# run the instructions, expect trap cause (0 = no trap)
#define TRAPS(cause, ...) li s1, 0; __VA_ARGS__; N; li t0, cause; bne s1, t0, fail
#define TO_S jal ra, to_s
#define TO_U jal ra, to_u

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0

    # M: reads zero, accesses do not trap
    TRAPS(0, csrr t2, MCINH)
    EQ(t2, zero)
    # writes are ignored: CY, IR and every HPM bit set, then read back
    TRAPS(0, li t1, -1; csrw MCINH, t1)
    csrr t0, MCINH
    EQ(t0, zero)
    TRAPS(0, csrs MCINH, t1)
    csrr t0, MCINH
    EQ(t0, zero)
    # with all ones written, mcycle and minstret still increment (the register holds zero)
    csrw MCINH, t1
    csrr t4, mcycle
    csrr t5, minstret
    nop
    nop
    nop
    nop
    csrr t0, mcycle
    csrr t1, minstret
    NE(t0, t4)
    NE(t1, t5)

    # S: machine-level CSR, illegal (cause 2) for read and write
    TO_S
    TRAPS(2, csrr t2, MCINH)
    TRAPS(2, csrw MCINH, zero)
    ecall
    # U: illegal as well
    TO_U
    TRAPS(2, csrr t2, MCINH)
    TRAPS(2, csrw MCINH, zero)
    ecall

    li t3, 1
fail:
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

to_s:
    li t0, MPP | MPIE
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    j to_m
to_u:
    li t0, MPP | MPIE
    csrc mstatus, t0
to_m:
    csrw mepc, ra
    mret

mtrap:
    csrr s1, mcause
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    li t0, 8
    beq s1, t0, mback
    li t0, 9
    beq s1, t0, mback
    mret
mback:
    li t0, MPP
    csrs mstatus, t0
    mret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

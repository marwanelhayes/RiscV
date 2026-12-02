# Directed B7 test: Sstc (Priv ch. 19). menvcfg.STCE (RV64 menvcfg[63], RV32 menvcfgh[31]), stimecmp
# and RV32 stimecmph, mip.STIP = (time >= stimecmp, unsigned) while STCE = 1 and read-only then,
# software-writable while STCE = 0 (and holding the last compare value when STCE falls: Priv leaves it open, Spike's choice), access rules (M always, S needs STCE and mcounteren.TM, U never),
# the supervisor timer interrupt taken in S. Only stimecmp values whose outcome does not depend on how
# fast time runs are used (0 always hits, a value with the top bit set or an all-ones high word never does).
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The M handler (mtrap) records mcause in s1 and skips the trapping instruction (ECALL from S/U returns to M);
# the S handler (strap) records scause in s1 and s5 = 2, then moves stimecmp out of reach so the interrupt is
# taken once. mtvec/stvec are direct.

#define MPP   0x1800
#define MPIE  0x80
#define SIE   0x2
#define STIP  0x20
#define STCSR 0x14D
#define STHCSR 0x15D
#define MENVH 0x31A

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
# run the instructions, expect trap cause (0 = no trap)
#define TRAPS(cause, ...) li s1, 0; __VA_ARGS__; N; li t0, cause; bne s1, t0, fail
# (mip & STIP) == v
#define STIP_IS(v) csrr t0, mip; andi t0, t0, STIP; li t1, v; EQ(t0, t1)
# sip view of STIP (STI delegated)
#define SIP_STIP_IS(v) csrr t0, sip; andi t0, t0, STIP; li t1, v; EQ(t0, t1)
#define TO_S jal ra, to_s
#define TO_U jal ra, to_u
#if __riscv_xlen == 64
# stimecmp := 0 (always reached), := top bit set (never reached, a signed compare would hit), := all ones
#define CMP_ZERO csrw STCSR, zero
#define CMP_TOP  li t0, 1; slli t0, t0, 63; csrw STCSR, t0
#define CMP_MAX  li t0, -1; csrw STCSR, t0
#define STCE_ON  li t0, 1; slli t0, t0, 63; csrs menvcfg, t0
#define STCE_OFF li t0, 1; slli t0, t0, 63; csrc menvcfg, t0
#define STCE_IS(v) csrr t0, menvcfg; srli t0, t0, 63; li t1, v; EQ(t0, t1)
#else
#define CMP_ZERO csrw STHCSR, zero; csrw STCSR, zero
#define CMP_TOP  lui t0, 0x80000; csrw STHCSR, t0; csrw STCSR, zero
#define CMP_MAX  li t0, -1; csrw STHCSR, t0; csrw STCSR, t0
#define STCE_ON  lui t0, 0x80000; csrs MENVH, t0
#define STCE_OFF lui t0, 0x80000; csrc MENVH, t0
#define STCE_IS(v) csrr t0, MENVH; srli t0, t0, 31; li t1, v; EQ(t0, t1)
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0

    # Reset: STCE = 0, stimecmp = 0, menvcfg(h) writable
    STCE_IS(0)
    csrr t0, STCSR
    EQ(t0, zero)
#if __riscv_xlen == 32
    csrr t0, STHCSR
    EQ(t0, zero)
#endif

    # STCE = 0: M reads/writes stimecmp (storage works), mip.STIP is software-writable
    li t0, 0x1234
    csrw STCSR, t0
    csrr t1, STCSR
    EQ(t0, t1)
    csrw STCSR, zero
    li t0, STIP
    csrs mip, t0
    STIP_IS(STIP)
    csrc mip, t0
    STIP_IS(0)
    # stimecmp = 0 reaches time, but STCE = 0 ignores it
    CMP_ZERO
    STIP_IS(0)

    # STCE = 0, TM = 1: S access illegal; U access illegal
    li t0, 2
    csrw mcounteren, t0
    TO_S
    TRAPS(2, csrr t0, STCSR)
    TRAPS(2, csrw STCSR, zero)
#if __riscv_xlen == 32
    TRAPS(2, csrr t0, STHCSR)
#endif
    ecall
    TO_U
    TRAPS(2, csrr t0, STCSR)
    ecall

    # STCE = 1, TM = 0: S illegal, M fine
    STCE_ON
    STCE_IS(1)
    csrw mcounteren, zero
    TO_S
    TRAPS(2, csrr t0, STCSR)
    TRAPS(2, csrw STCSR, zero)
    ecall
    csrr t0, STCSR             # M never traps
    # U illegal with TM = 1 as well (stimecmp is an S-level CSR)
    li t0, 2
    csrw mcounteren, t0
    TO_U
    TRAPS(2, csrr t0, STCSR)
    ecall

    # STCE = 1, TM = 1: S may access
    TO_S
    TRAPS(0, csrr t0, STCSR)
    TRAPS(0, CMP_MAX)
    ecall

    # STIP follows the compare, unsigned 64-bit; software writes are ignored
    li s0, STIP
    CMP_MAX
    STIP_IS(0)
    csrs mip, s0
    STIP_IS(0)
    CMP_TOP
    STIP_IS(0)                 # a signed compare would see a negative value and hit
    CMP_ZERO
    STIP_IS(STIP)
    csrc mip, s0
    STIP_IS(STIP)
    li t0, STIP
    csrw mideleg, t0
    SIP_STIP_IS(STIP)
    CMP_MAX
    SIP_STIP_IS(0)
#if __riscv_xlen == 32
    # the high half is compared: low word 0 is reached, high word all ones is not
    csrw STCSR, zero
    csrw STHCSR, zero
    STIP_IS(STIP)
    li s2, -1
    csrw STHCSR, s2
    STIP_IS(0)
    csrr t1, STHCSR
    EQ(t1, s2)
    csrr t1, STCSR
    EQ(t1, zero)
#endif

    # STCE falls: the software STIP bit held the compare while STCE = 1, so it keeps that value (1) and is writable
    CMP_ZERO
    STIP_IS(STIP)
    STCE_OFF
    STCE_IS(0)
    STIP_IS(STIP)
    csrc mip, s0
    STIP_IS(0)
    csrs mip, s0
    STIP_IS(STIP)
    csrc mip, s0
    STIP_IS(0)

    # STCE = 1: S writes stimecmp, the supervisor timer interrupt is taken in S (delegated, SIE, STIE)
    STCE_ON
    CMP_MAX
    li t0, STIP
    csrw mideleg, t0
    csrw mie, t0
    csrsi mstatus, SIE
    li s1, 0
    li s5, 0
    TO_S
    TRAPS(0, nop)
    li s5, 0
    CMP_ZERO                   # time >= 0: pending; taken before the next instruction
    nop
    N
    li t0, 2
    bne s5, t0, fail           # the S handler ran
    li t0, 1
    slli t0, t0, __riscv_xlen - 1
    ori t0, t0, 5              # interrupt, supervisor timer
    EQ(s1, t0)
    SIP_STIP_IS(0)             # the handler moved stimecmp past time: STIP fell
    ecall
    # the same interrupt in M with STI delegated is not taken (S interrupts never in M)
    CMP_ZERO
    nop
    nop
    li s5, 0
    N
    bne s5, zero, fail
    CMP_MAX
    csrw mie, zero
    csrw mideleg, zero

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
    li s5, 1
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

strap:
    csrr s1, scause
    li s5, 2
    CMP_MAX
    sret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

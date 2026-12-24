# Directed test: trap entry and xRET preserve the LR reservation. Each case runs LR, takes a
# trap, returns with MRET or SRET and expects the matching SC to succeed and write memory. Neither handler
# touches memory, so nothing else may invalidate the reservation.
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# mtrap counts traps in s5 and skips the trapping instruction (an interrupt clears SSIP instead); with
# s7 != 0 it returns to M, otherwise to the trapping mode. strap counts in s6, skips and uses SRET.

#define MPP  0x1800
#define MPIE 0x80
#define MIE  0x8

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define NE(a, b) N; beq a, b, fail
#define TO_S jal ra, to_s
#define TO_U jal ra, to_u
#define BACK_M li s7, 1; ebreak

# LR, the trapping instructions, SC: m and s are the expected trap counts of mtrap and strap
#define KEPT(sfx, lx, val, m, s, ...) li a2, val; li s5, 0; li s6, 0; lr.sfx a4, (a1); __VA_ARGS__; \
    sc.sfx a3, a2, (a1); EQ(a3, zero); lx a4, 0(a1); EQ(a4, a2); li t4, m; EQ(s5, t4); li t4, s; EQ(s6, t4)
#define KEPT_W(val, m, s, ...) KEPT(w, lw, val, m, s, __VA_ARGS__)
#define KEPT_D(val, m, s, ...) KEPT(d, ld, val, m, s, __VA_ARGS__)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    csrwi pmpcfg0, 0x1F         # NAPOT RWX over everything for S and U
    la a1, word
    li s7, 0

    # M: ECALL, illegal instruction, EBREAK, each returning with MRET
    KEPT_W(0x11, 1, 0, ecall)
    li a2, 0x99
    sc.w a3, a2, (a1)           # the successful SC consumed the reservation
    NE(a3, zero)
    KEPT_W(0x12, 1, 0, .word 0)
    KEPT_W(0x13, 1, 0, ebreak)
#if __riscv_xlen == 64
    KEPT_D(0x14, 1, 0, ecall)
#endif

    # M: a software interrupt between LR and SC
    csrwi mie, 2
    csrwi mip, 2
    KEPT_W(0x15, 1, 0, csrsi mstatus, MIE; nop)
    csrci mstatus, MIE
    csrw mie, zero

    # illegal (2) and ECALL from U (8) are delegated to S
    li t0, 0x104
    csrw medeleg, t0

    # S: trap to S and SRET; ECALL to M and MRET
    TO_S
    KEPT_W(0x21, 0, 1, .word 0)
    KEPT_W(0x22, 1, 0, ecall)
    KEPT_W(0x23, 1, 1, .word 0; ecall)
#if __riscv_xlen == 64
    KEPT_D(0x24, 0, 1, .word 0)
    KEPT_D(0x25, 1, 0, ecall)
#endif
    BACK_M

    # U: ECALL to S and SRET; EBREAK to M and MRET
    TO_U
    KEPT_W(0x31, 0, 1, ecall)
    KEPT_W(0x32, 1, 0, ebreak)
    BACK_M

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

    .balign 4
mtrap:
    addi s5, s5, 1
    csrr t0, mcause
    bltz t0, mirq
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    beqz s7, 1f
    li s7, 0
    li t0, MPP
    csrs mstatus, t0
1:  mret
mirq:
    csrci mip, 2
    mret

    .balign 4
strap:
    addi s6, s6, 1
    csrr t0, sepc
    addi t0, t0, 4
    csrw sepc, t0
    sret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

    .section .data
    .balign 8
word:
    .dword 0

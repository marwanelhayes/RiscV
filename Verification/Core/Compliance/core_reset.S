# Directed test: reset during operation. Each pass checks the state left by reset (no reservation, MPRV and MIE clear),
# asks the bench for a reset with the request word and then keeps the core busy until the reset arrives:
# dirty evictions, AMO, LR, FP divide, translated accesses, SFENCE.VMA, FENCE.I, S and U mode. The bench limits
# the number of resets, so the last pass runs to the end. Every word is written before it is read, because reset
# drops the dirty lines.
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).

#define REQUEST 0x5E5E7E57
#define MPP     0x1800
#define MPP_S   0x800
#define MPRV    0x20000
#define FS      0x2000

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define NE(a, b) N; beq a, b, fail

#if __riscv_xlen == 64
#define SPTE sd
#define SATP_MODE (8 << 60)
#else
#define SPTE sw
#define SATP_MODE (1 << 31)
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    csrwi pmpcfg0, 0x1F         # NAPOT RWX over everything for S and U
    la a1, word
    li a2, 0x99
    sw zero, 0(a1)
    sc.w a3, a2, (a1)           # reset cleared the reservation
    NE(a3, zero)
    csrr a3, mstatus
    li t0, MPRV | 0x8           # reset clears MPRV and MIE
    and a3, a3, t0
    EQ(a3, zero)
    la t0, request
    li t1, REQUEST
    sw t1, 0(t0)

    li s0, 6                    # activity loops
loop:
    la t0, data                 # dirty lines over more than the cache
    li t1, 64
1:  sw t1, 0(t0)
    addi t0, t0, 16
    addi t1, t1, -1
    bnez t1, 1b
    li t2, 5
    amoadd.w a3, t2, (a1)
    li t0, FS
    csrs mstatus, t0
    li t0, 0x40400000
    fmv.w.x f1, t0
    fdiv.s f2, f1, f1
    fsqrt.s f3, f1
    la t0, root                 # identity leaf over the low addresses: R W X A D
    li t1, 0xCF
    SPTE t1, 0(t0)
    srli t0, t0, 12
    li t1, SATP_MODE
    or t0, t0, t1
    csrw satp, t0
    sfence.vma
    li t0, MPRV | MPP_S         # translated loads and stores: page-table walk
    csrs mstatus, t0
    sw s0, 4(a1)
    lw a3, 4(a1)
    li t0, MPRV | MPP
    csrc mstatus, t0
    EQ(a3, s0)
    fence.i
    li t0, MPP_S                # a stretch in S, back with ECALL
    csrs mstatus, t0
    la t0, smode
    csrw mepc, t0
    mret
smode:
    li t1, 40
1:  sfence.vma
    lw a3, 4(a1)
    addi t1, t1, -1
    bnez t1, 1b
    ecall
back_s:
    la t0, umode                # the identity leaf has U = 0: run U untranslated
    csrw mepc, t0
    csrw satp, zero
    li t0, MPP
    csrc mstatus, t0
    mret
umode:
    li t1, 200
1:  lw a3, 4(a1)
    addi t1, t1, -1
    bnez t1, 1b
    ecall
back_u:
    lr.w a3, (a1)               # left open for the next reset
    addi s0, s0, -1
    bnez s0, loop

    li a0, 1
    j done
fail:
    mv a0, t3
done:
    la t0, tohost
    sw a0, 0(t0)
1:  j 1b

# ECALL from S resumes in M at back_s, from U at back_u; any other trap fails.
    .balign 4
mtrap:
    csrr t0, mcause
    li t1, 9
    la t2, back_s
    beq t0, t1, 1f
    li t1, 8
    la t2, back_u
    bne t0, t1, fail
1:  jr t2

    .section .tohost, "aw", @progbits
    .balign 64
    .globl tohost
tohost: .dword 0
    .balign 64
    .globl fromhost
fromhost: .dword 0

    .data
    .balign 16
word:    .word 0, 0
request: .word 0
    .balign 16
data:    .zero 8192
    .balign 4096
root:    .zero 4096

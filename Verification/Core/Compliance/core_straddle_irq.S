# Directed test: interrupts between the two fetches of a straddling instruction, and with a second-half fetch
# fault pending. The program asks the bench for random interrupt pulses with the request word, then runs in U
# mode through 32-bit instructions that all straddle a word boundary, and calls one whose second half PMP
# denies. Interrupts trap to M at any instruction; a lost or repeated instruction changes the final sum, and a
# wrong mepc or mtval fails.
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# s1 counts interrupts, s2 counts fetch faults.

#define REQUEST 0x5E5E1299
#define LOOPS   300
#define ADDS    40

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define NE(a, b) N; beq a, b, fail

    .option norvc
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, denied               # entry 0: NA4 without permission, entry 1: NAPOT RWX
    srli t0, t0, 2
    csrw pmpaddr0, t0
    li t0, -1
    csrw pmpaddr1, t0
    li t0, 0x1F10
    csrw pmpcfg0, t0
    li t0, 0xAAA                # MSIE, MTIE, MEIE, SEIE and SSIE
    csrw mie, t0
    li s1, 0
    li s2, 0
    li a0, 0
    li s0, LOOPS
    la t0, request
    li t1, REQUEST
    sw t1, 0(t0)
    li t0, 0x1800
    csrc mstatus, t0
    la t0, uloop
    csrw mepc, t0
    mret

uloop:
    jal ra, target              # jump straight to a straddling instruction
    jal ra, faulting
    addi s0, s0, -1
    bnez s0, uloop
    ecall

# every addi starts at offset 2 mod 4
    .balign 16
straddle:
    .option rvc
    c.nop
target:
    .option norvc
    .rept ADDS
    addi a0, a0, 1
    .endr
    ret

# the upper half of the instruction at faulty lies in the denied word
    .balign 16
faulting:
    .option rvc
    c.nop
    c.nop
    c.nop
    .option norvc
faulty:
    addi a0, a0, 1
    .balign 16

# Interrupts return to the interrupted instruction, the fetch fault returns to the caller.
    .balign 4
mtrap:
    csrr t4, mcause
    bltz t4, interrupt
    li t5, 8
    beq t4, t5, finish
    li t5, 1
    EQ(t4, t5)
    csrr t4, mepc
    la t5, faulty
    EQ(t4, t5)
    csrr t4, mtval
    la t5, denied
    EQ(t4, t5)
    addi s2, s2, 1
    csrw mepc, ra
    mret
interrupt:
    addi s1, s1, 1
    csrci mip, 2
    mret

finish:
    li t4, LOOPS * ADDS
    EQ(a0, t4)
    li t4, LOOPS
    EQ(s2, t4)
    NE(s1, zero)
    li a0, 1
    j done
fail:
    mv a0, t3
done:
    la t0, tohost
    sw a0, 0(t0)
1:  j 1b

    .equ denied, faulty + 2

    .section .tohost, "aw", @progbits
    .balign 64
    .globl tohost
tohost: .dword 0
    .balign 64
    .globl fromhost
fromhost: .dword 0

    .data
    .balign 16
request: .word 0

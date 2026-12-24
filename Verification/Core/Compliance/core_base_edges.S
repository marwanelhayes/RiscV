# Directed test: base-ISA edges.
#   - every FENCE field variant, FENCE.TSO and PAUSE are no-ops (unused and reserved fields are ignored)
#   - reserved OP-32 encodings (M funct3 001/010/011) are illegal on RV64; every OP-32 is illegal on RV32
#   - illegal instructions write zero to mtval (M) and to stval (delegated to S), from M, S and U
#   - JAL / JALR write the address of the next instruction
#   - a write to x0 from any result source is dropped
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# The handlers record cause/tval/epc in s1/s2/s3 and the handler (1 = M, 2 = S) in s5, resume at s6 in the
# trapping mode and poison their tval with all ones for the next trap; ECALL from S/U returns to M.

#define MPP  0x1800
#define MPIE 0x80

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define TO_S jal ra, to_s
#define TO_U jal ra, to_u

# the word w changes no register, does not trap and falls through to PC + 4
#define FENCE_NOP(w) li a0, 0x55; li a1, 0x66; li t6, 0x77; li s7, 0; N; la s6, fail; .word w; addi s7, s7, 1; \
    li t4, 1; EQ(s7, t4); li t4, 0x55; EQ(a0, t4); li t4, 0x66; EQ(a1, t4); li t4, 0x77; EQ(t6, t4)

# the instruction is illegal: handler h, cause 2, tval 0, epc = its address, a0 unchanged
#define ILL(h, ...) li a0, 0x55; li s1, 0; li s5, 0; la s6, 9f; 8: __VA_ARGS__; 9: \
    li t4, 2; EQ(s1, t4); EQ(s2, zero); la t4, 8b; EQ(s3, t4); li t4, h; EQ(s5, t4); li t4, 0x55; EQ(a0, t4)

# run the instructions, then x0 still reads zero one and two instructions later
#define X0(...) N; la s6, fail; __VA_ARGS__; add t1, zero, zero; or t2, zero, zero; \
    N; bnez t1, fail; N; bnez t2, fail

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
    csrw mtval, t0
    csrw stval, t0

    # FENCE: fm, pred, succ, rs1, rd in every combination class
    FENCE_NOP(0x0000000F)       # pred = succ = 0
    FENCE_NOP(0x0FF0000F)       # iorw, iorw
    FENCE_NOP(0x0F00000F)       # pred only
    FENCE_NOP(0x00F0000F)       # succ only
    FENCE_NOP(0x8330000F)       # FENCE.TSO
    FENCE_NOP(0x0100000F)       # PAUSE
    FENCE_NOP(0x8FF0000F)       # fm = 1000 with reserved pred/succ
    FENCE_NOP(0x1FF0000F)       # reserved fm
    FENCE_NOP(0xF000000F)       # reserved fm, empty sets
    FENCE_NOP(0x0FF5850F)       # rs1 = a1, rd = a0
    FENCE_NOP(0xFFFF8F8F)       # every field all ones: rs1 = rd = t6

    # OP-32, rd = a0, rs1 = a1, rs2 = a2
    ILL(1, .word 0x02C5953B)    # funct7 0000001, funct3 001
    ILL(1, .word 0x02C5A53B)    # funct3 010
    ILL(1, .word 0x02C5B53B)    # funct3 011
#if __riscv_xlen == 32
    ILL(1, .word 0x00C5853B)    # ADDW
    ILL(1, .word 0x40C5853B)    # SUBW
    ILL(1, .word 0x00C5953B)    # SLLW
    ILL(1, .word 0x00C5D53B)    # SRLW
    ILL(1, .word 0x40C5D53B)    # SRAW
    ILL(1, .word 0x02C5853B)    # MULW
    ILL(1, .word 0x02C5C53B)    # DIVW
    ILL(1, .word 0x02C5D53B)    # DIVUW
    ILL(1, .word 0x02C5E53B)    # REMW
    ILL(1, .word 0x02C5F53B)    # REMUW
#endif

    # illegal trap value: M, then S and U delegated to S (the 16-bit parcel is followed by C.NOP)
    ILL(1, .word 0)
    ILL(1, .word 0xFFFFFFFF)
    ILL(1, csrw cycle, zero)
    li t0, 4
    csrw medeleg, t0
    ILL(1, .word 0)             # M traps ignore medeleg
    TO_S
    ILL(2, .word 0)
    ILL(2, csrr a0, mscratch)
    ILL(2, .half 0x0000, 0x0001)
    ILL(2, .word 0x02C5953B)
    ecall
    TO_U
    ILL(2, .word 0)
    ILL(2, csrr a0, sstatus)
    ILL(2, .half 0x0000, 0x0001)
    ecall
    csrw medeleg, zero

    # link = address of the next instruction: forward, backward, rd = rs1
    la s6, fail
    la t4, 1f
    jal ra, 2f
1:  j fail
2:  EQ(ra, t4)
    la t4, 4f
    j 5f
3:  EQ(t0, t4)
    j 6f
5:  jal t0, 3b
4:  j fail
6:  la t4, 7f
    la t1, 8f
    jalr ra, 0(t1)
7:  j fail
8:  EQ(ra, t4)
    la t4, 1f
    la t0, 2f
    jalr t0, 0(t0)
1:  j fail
2:  EQ(t0, t4)

    # x0 as destination of every result source, each with a non-zero result
    li t0, 0x2000               # FS = Initial
    csrs mstatus, t0
    la a1, buf
    li a2, 7
    li a3, 2
    li t0, 0x3F800000
    fmv.w.x f1, t0
    csrw mscratch, a2
    X0(add zero, a2, a3)
    X0(addi zero, a2, 1)
    X0(lui zero, 0x12345)
    X0(auipc zero, 1)
#if __riscv_xlen == 64
    X0(addiw zero, a2, 1)
    X0(addw zero, a2, a3)
    X0(ld zero, 0(a1))
#endif
    X0(lw zero, 0(a1))
    X0(lbu zero, 0(a1))
    X0(mul zero, a2, a3)
    X0(div zero, a2, a3)
    X0(csrr zero, mscratch)
    X0(csrrw zero, mscratch, a2)
    X0(csrrs zero, mscratch, a3)
    X0(jal zero, 1f; 1:)
    la t0, 1f
    X0(jalr zero, 0(t0); 1:)
    X0(lr.w zero, (a1))
    sc.w t0, a2, (a1)           # consume the reservation
    X0(sc.w zero, a2, (a1))     # no reservation: result 1
    X0(amoadd.w zero, a2, (a1))
    X0(fmv.x.w zero, f1)
    X0(fcvt.w.s zero, f1)
    X0(feq.s zero, f1, f1)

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
    csrr s1, mcause
    li t0, 8
    beq s1, t0, mback
    li t0, 9
    beq s1, t0, mback
    csrr s2, mtval
    csrr s3, mepc
    li s5, 1
    li t0, -1
    csrw mtval, t0
    csrw mepc, s6
    mret
mback:
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    li t0, MPP
    csrs mstatus, t0
    mret

    .balign 4
strap:
    csrr s1, scause
    csrr s2, stval
    csrr s3, sepc
    li s5, 2
    li t0, -1
    csrw stval, t0
    csrw sepc, s6
    sret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

    .section .data
    .balign 8
buf:
    .dword 0x1122334455667788

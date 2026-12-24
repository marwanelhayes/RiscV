# Directed test: privilege edges at both XLEN (Sv32 / Sv39).
#   - a load, store, AMO or LR denied by PMP or by page permissions (U bit, SUM, R, W, MXR) as S or U
#     leaves rd and memory unchanged, with mtval = the address
#   - S fetch of a U page (SUM 0 and 1) and U fetch of an S page fault; MPRV does not translate fetch
#   - S cannot write medeleg / mideleg
#   - mconfigptr and tdata3 read 0; RV32-only high-half CSRs are illegal on RV64
#   - with mstatus.FS = Off, F/D instructions and FP CSR accesses in S and U are illegal and change no FPR,
#     fflags, frm, memory or FS
#   - a pending interrupt enabled by MRET, SRET or a CSR write is taken before the next instruction
#   - an interrupt that wakes WFI returns to WFI + 4; with the global enable clear, WFI resumes there
#   - tval of ECALL, EBREAK and interrupts; scause holds 0-31
#   - HINT encodings change no register, CSR or memory; a faulting load to x0 still traps
#   - SFENCE.VMA by address, ASID and both; a non-canonical address raises nothing
#   - a wrong-path fetch behind a taken branch or a trap into an unmapped or absent page raises no fault
# Data accesses run in M with MPRV = 1 and MPP = S / U; the code is mapped by no page table.
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed (n counts the checks in source order).
# Every expected trap checks mcause, mtval and mepc against s1/s2/s3 and resumes in M at s4; s5 holds
# mstatus at trap entry. Every other trap fails.

#define N li t3, (((__COUNTER__) + 1) << 1) | 1
#define EQ(a, b) N; bne a, b, fail
#define ARM(cause, addr, epc, resume) N; li s1, cause; mv s2, addr; la s3, epc; la s4, resume
#define MS(v) li t0, v; csrw mstatus, t0

#define MPP_S 0x800
#define MPP_M 0x1800
#define MPRV  0x20000
#define SUM   0x40000
#define MXR   0x80000
#define AS_S  (MPRV | MPP_S)
#define AS_U  MPRV

#define V_ 0x01
#define R_ 0x02
#define W_ 0x04
#define X_ 0x08
#define U_ 0x10
#define AD 0xC0

#define WORD 0x11223344
#define VA(n) (0x400000 + (n) * 0x1000)

#if __riscv_xlen == 64
#define SREG sd
#define LREG ld
#define REGB 8
#define SPTE sd
#define PTEB 8
#else
#define SREG sw
#define LREG lw
#define REGB 4
#define SPTE sw
#define PTEB 4
#endif
# tbl[idx] = pointer or leaf to page with flags
#define PTE(tbl, idx, page, flags) la t0, tbl; la t1, page; srli t1, t1, 2; ori t1, t1, flags; \
    SPTE t1, (idx) * PTEB(t0)

# the access at t1 faults under mstatus ms; a0 and the physical word keep their values
#define DF(cause, ms, ...) li a0, 0x5AD; ARM(cause, t1, 1f, 2f); MS(ms); 1: __VA_ARGS__; j fail; \
    2: li t4, 0x5AD; EQ(a0, t4); lw t4, 0(s0); li t5, WORD; EQ(t4, t5)
# load and LR fault with cause ldc, store and AMO with cause stc
#define ALL4(ldc, stc, ms) DF(ldc, ms, lw a0, 0(t1)); DF(ldc, ms, lr.w a0, (t1)); \
    DF(stc, ms, sw a2, 0(t1)); DF(stc, ms, amoswap.w a0, a2, (t1))
# the load at t1 succeeds under mstatus ms
#define LDOK(ms) li a0, 0; N; MS(ms); lw a0, 0(t1); csrw mstatus, zero; li t4, WORD; EQ(a0, t4)
# instruction page fault on the first fetch at va in the mode of ms
#define FEF(ms, va) N; li s1, 12; li s2, va; li s3, va; la s4, 1f; MS(ms); li t0, va; csrw mepc, t0; mret; 1:
# the instruction run in the mode of ms is illegal (mtval 0)
#define ILL(ms, ...) ARM(2, zero, 1f, 2f); MS(ms); la t0, 1f; csrw mepc, t0; mret; 1: __VA_ARGS__; j fail; 2:
# illegal with FS = Off: a0 and FS unchanged
#define FPOFF(ms, ...) li a0, 0x5AD; ILL(ms, __VA_ARGS__); li t4, 0x5AD; EQ(a0, t4); \
    srli t4, s5, 13; andi t4, t4, 3; EQ(t4, zero)
#define FPALL(ms) FPOFF(ms, fadd.s f3, f1, f1); FPOFF(ms, fdiv.s f3, f1, f2); FPOFF(ms, fmadd.s f3, f1, f1, f1); \
    FPOFF(ms, fadd.d f3, f1, f1); FPOFF(ms, fmv.w.x f3, zero); FPOFF(ms, fmv.x.w a0, f1); \
    FPOFF(ms, flw f3, 0(s0)); FPOFF(ms, fld f3, 0(s0)); FPOFF(ms, fsw f3, 0(s0)); FPOFF(ms, fsd f3, 0(s0)); \
    FPOFF(ms, csrr a0, fflags); FPOFF(ms, csrw fflags, zero); FPOFF(ms, csrw frm, zero); FPOFF(ms, csrw fcsr, zero)


#define IRQ(code) ((1 << (__riscv_xlen - 1)) | (code))
#define SSIP 0x2
#define STIP 0x20
#define MIE_ 0x8
#define MPIE_ 0x80
#define SIE_ 0x2
#define SPIE_ 0x20
#define SPP_ 0x100
# no interrupt enabled, pending or delegated; records and trap values cleared
#define CLR csrw mie, zero; csrw mip, zero; csrw mideleg, zero; MS(0); li t0, -1; csrw mtval, t0; \
    csrw stval, t0; li s10, 0; li a0, 0
# one interrupt, cause c, xepc = lbl (that instruction not yet executed), tval 0; it runs once afterwards
#define TOOK(c, lbl) li t4, 1; EQ(s10, t4); li t4, IRQ(c); EQ(s6, t4); la t4, lbl; EQ(s7, t4); EQ(s8, zero); \
    EQ(s9, zero); li t4, 1; EQ(a0, t4)
# run in S until ECALL, which returns to M at the label
#define TO_S(sts, end) la s11, end; MS(MPP_S | (sts)); la t0, 6f; csrw mepc, t0; mret; 6:
# one synchronous trap in the mode of sts: cause c, mtval tv
#define TRAPV(sts, c, tv, ...) li t0, -1; csrw mtval, t0; li s4, -1; la s11, 7f; MS(sts); la t0, 6f; \
    csrw mepc, t0; mret; 6: __VA_ARGS__; j fail; 7: li t4, c; EQ(s5, t4); tv; EQ(s4, t4)
#define TV0 mv t4, zero
#define TVPC la t4, 6b
# tv is 0 or the address of the EBREAK
#define TRAPB(sts) li t0, -1; csrw mtval, t0; la s11, 7f; MS(sts); la t0, 6f; csrw mepc, t0; mret; \
    6: ebreak; j fail; 7: li t4, 3; EQ(s5, t4); beqz s4, 9f; la t4, 6b; EQ(s4, t4); 9:
# stimecmp = time + 500
#if __riscv_xlen == 64
#define ARM_TIMER csrr t0, time; addi t0, t0, 500; csrw 0x14D, t0
#define STCE li t0, 1; slli t0, t0, 63; csrs menvcfg, t0
#else
#define ARM_TIMER 8: csrr t2, timeh; csrr t0, time; csrr t1, timeh; bne t1, t2, 8b; addi t4, t0, 500; \
    sltu t5, t4, t0; add t2, t2, t5; li t5, -1; csrw 0x14D, t5; csrw 0x15D, t2; csrw 0x14D, t4
#define STCE lui t0, 0x80000; csrs 0x31A, t0
#endif
# CSR pointer of the mapping and its satp ASID, one data leaf at VA(5)
#if __riscv_xlen == 64
#define ASID_SHIFT 44
#else
#define ASID_SHIFT 22
#endif
#define ASID 3
#define WORD2 0x55667788
# last VA page of l0, and the table entry that covers the page after it
#define LAST (4096 / PTEB - 1)
#if __riscv_xlen == 64
#define NEXT_TABLE l1
#define NEXT_IDX 3
#else
#define NEXT_TABLE root
#define NEXT_IDX 2
#endif
# the leaf of VA(5) goes to pg, is used, moves to pg2; after the fence the access sees pg2
#define REMAP(...) PTE(l0, 5, pg, V_ | R_ | AD); sfence.vma; li t1, VA(5); LDOK(AS_S); \
    PTE(l0, 5, pg2, V_ | R_ | AD); li t5, VA(5); li t6, ASID; __VA_ARGS__; li t1, VA(5); LDVAL(AS_S, WORD2)
#define LDVAL(ms, v) li a0, 0; N; MS(ms); lw a0, 0(t1); csrw mstatus, zero; li t4, v; EQ(a0, t4)
# enter S at VA(n): the only trap is the ECALL at VA(n) + off
#define SPEC(n, off) sfence.vma; N; li s1, 9; li s2, 0; li s3, VA(n) + (off); la s4, 5f; MS(MPP_S); \
    li t0, VA(n); csrw mepc, t0; mret; 5:

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s1, -1
    la s0, pg
    li a2, -1
    li t0, -1
    csrw pmpaddr1, t0           # entry 1: NAPOT RWX background
    li t0, 0x1F00
    csrw pmpcfg0, t0
    sfence.vma

    # S cannot write the delegation registers
    ILL(MPP_S, csrw medeleg, a2)
    csrr t4, medeleg
    EQ(t4, zero)
    ILL(MPP_S, csrw mideleg, a2)
    csrr t4, mideleg
    EQ(t4, zero)

    # mconfigptr and tdata3 read 0; the RV32-only high halves do not exist on RV64
    li a0, -1
    csrr a0, 0xF15
    EQ(a0, zero)
    li a0, -1
    csrr a0, 0x7A3
    EQ(a0, zero)
#if __riscv_xlen == 64
    ILL(MPP_M, csrr a0, 0x312)
    ILL(MPP_M, csrr a0, 0x31A)
    ILL(MPP_M, csrr a0, 0xC81)
    ILL(MPP_M, csrr a0, 0xC82)
    ILL(MPP_M, csrr a0, 0xB82)
#endif

    # PMP: entry 0 = NA4 over the word, no permission
    srli t0, s0, 2
    csrw pmpaddr0, t0
    li t0, 0x1F10
    csrw pmpcfg0, t0
    sfence.vma
    mv t1, s0
    ALL4(5, 7, AS_S)
    ALL4(5, 7, AS_U)
    li t0, 0x1F00
    csrw pmpcfg0, t0

    # one 4 KiB page of data behind five leaves at VA(0..4)
#if __riscv_xlen == 64
    PTE(root, 0, l1, V_)
    PTE(l1, 2, l0, V_)
#else
    PTE(root, 1, l0, V_)
#endif
    PTE(l0, 0, pg, V_ | R_ | W_ | AD)
    PTE(l0, 1, pg, V_ | R_ | W_ | U_ | AD)
    PTE(l0, 2, pg, V_ | X_ | AD)
    PTE(l0, 3, pg, V_ | X_ | U_ | AD)
    PTE(l0, 4, pg, V_ | R_ | AD)
    la t0, root
    srli t0, t0, 12
#if __riscv_xlen == 64
    li t1, 0x8000000000000000
#else
    li t1, 0x80000000
#endif
    or t0, t0, t1
    csrw satp, t0
    sfence.vma

    li t1, VA(1)                # U page, S without SUM
    ALL4(13, 15, AS_S)
    LDOK(AS_S | SUM)
    li t1, VA(0)                # S page, U
    ALL4(13, 15, AS_U)
    DF(13, AS_U | MXR, lw a0, 0(t1))
    LDOK(AS_S)
    li t1, VA(2)                # X-only S page: MXR makes it readable, never writable
    ALL4(13, 15, AS_S)
    LDOK(AS_S | MXR)
    DF(15, AS_S | MXR, sw a2, 0(t1))
    DF(15, AS_S | MXR, amoswap.w a0, a2, (t1))
    li t1, VA(3)                # X-only U page: MXR does not replace SUM
    ALL4(13, 15, AS_U)
    LDOK(AS_U | MXR)
    DF(15, AS_U | MXR, sw a2, 0(t1))
    DF(13, AS_S | MXR, lw a0, 0(t1))
    LDOK(AS_S | MXR | SUM)
    li t1, VA(4)                # read-only S page
    DF(15, AS_S, sw a2, 0(t1))
    DF(15, AS_S, amoswap.w a0, a2, (t1))
    LDOK(AS_S)

    FEF(MPP_S, VA(3))
    FEF(MPP_S | SUM, VA(3))
    FEF(0, VA(2))
    csrw satp, zero
    sfence.vma

    # FS = Off in S and U
    MS(0x2000)                  # FS = Initial
    li t0, 0x3F800000
    fmv.w.x f1, t0              # 1.0
    fmv.w.x f2, zero            # +0.0: a division would raise DZ
    li t0, 0x12345678
    fmv.w.x f3, t0
    csrwi fflags, 0x15
    csrwi frm, 2
    FPALL(MPP_S)
    FPALL(0)
    li t0, 0x2000
    csrs mstatus, t0
    fmv.x.w t4, f3
    li t5, 0x12345678
    EQ(t4, t5)
    csrr t4, fflags
    li t5, 0x15
    EQ(t4, t5)
    csrr t4, frm
    li t5, 2
    EQ(t4, t5)
    lw t4, 0(s0)
    li t5, WORD
    EQ(t4, t5)
    lw t4, 4(s0)
    EQ(t4, zero)

    # a load to x0 that faults traps like any load (page, PMP, address outside memory)
    sfence.vma
    la t0, root
    srli t0, t0, 12
#if __riscv_xlen == 64
    li t1, 0x8000000000000000
#else
    li t1, 0x80000000
#endif
    or t0, t0, t1
    li t1, ASID << ASID_SHIFT
    or t0, t0, t1
    csrw satp, t0
    sfence.vma
    li t1, VA(1)
    DF(13, AS_S, lw zero, 0(t1))
    DF(13, AS_S, lb zero, 0(t1))
    li t1, 0x20000
    csrw satp, zero
    DF(5, AS_S, lw zero, 0(t1))
    srli t0, s0, 2
    csrw pmpaddr0, t0
    li t0, 0x1F10
    csrw pmpcfg0, t0
    sfence.vma
    mv t1, s0
    DF(5, AS_S, lw zero, 0(t1))
    li t0, 0x1F00
    csrw pmpcfg0, t0
    la t0, root
    srli t0, t0, 12
#if __riscv_xlen == 64
    li t1, 0x8000000000000000
#else
    li t1, 0x80000000
#endif
    or t0, t0, t1
    li t1, ASID << ASID_SHIFT
    or t0, t0, t1
    csrw satp, t0
    sfence.vma

    # SFENCE.VMA: all, by address, by ASID, by both
    REMAP(sfence.vma)
    REMAP(sfence.vma t5, zero)
    REMAP(sfence.vma zero, t6)
    REMAP(sfence.vma t5, t6)
#if __riscv_xlen == 64
    # a non-canonical address in rs1: no exception (every trap here fails)
    li t5, 1 << 62
    sfence.vma t5, zero
    sfence.vma t5, t6
    li t1, VA(5)
    LDVAL(AS_S, WORD2)
#endif

    # wrong-path fetch into the next page: unmapped, or leaf beyond memory
    PTE(l0, 6, spec_a, V_ | X_ | AD)
    PTE(l0, 8, spec_b, V_ | X_ | AD)
    PTE(l0, 10, spec_a, V_ | X_ | AD)
    PTE(l0, 12, spec_b, V_ | X_ | AD)
    li t1, (0x40000 >> 2) | V_ | X_ | AD
    la t0, l0
    SPTE t1, 11 * PTEB(t0)
    SPTE t1, 13 * PTEB(t0)
    SPEC(6, 4)
    SPEC(8, 0xFFC)
    SPEC(10, 4)
    SPEC(12, 0xFFC)
    # the next page needs another last-level table, whose address is beyond memory: the walk itself faults
    li t1, (0x40000 >> 2) | V_
    la t0, NEXT_TABLE
    SPTE t1, NEXT_IDX * PTEB(t0)
    PTE(l0 + 4096 - PTEB, 0, spec_a, V_ | X_ | AD)
    SPEC(LAST, 4)
    PTE(l0 + 4096 - PTEB, 0, spec_b, V_ | X_ | AD)
    SPEC(LAST, 0xFFC)
    csrw satp, zero
    sfence.vma

    # HINT encodings: no register, CSR or memory changes
    csrw mscratch, a2
    la t0, hregs
    .irp r,1,2,3,4,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    li x\r, 0x100 + \r
    .endr
    la x5, hregs
    .irp r,1,2,3,4,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    SREG x\r, \r * REGB(x5)
    .endr
    lui x0, 0x12345
    auipc x0, 0x12345
    addi x0, x1, 5
    addi x0, x0, 1
    andi x0, x1, 3
    ori x0, x1, 3
    xori x0, x1, 3
    slti x0, x1, 3
    sltiu x0, x1, 3
    slli x0, x1, 3
    srli x0, x1, 3
    srai x0, x1, 3
    add x0, x1, x2
    sub x0, x1, x2
    and x0, x1, x2
    or x0, x1, x2
    xor x0, x1, x2
    sll x0, x1, x2
    srl x0, x1, x2
    sra x0, x1, x2
    slt x0, x1, x2
    sltu x0, x1, x2
#if __riscv_xlen == 64
    addiw x0, x1, 3
    slliw x0, x1, 3
    srliw x0, x1, 3
    sraiw x0, x1, 3
    addw x0, x1, x2
    subw x0, x1, x2
    sllw x0, x1, x2
    srlw x0, x1, x2
    sraw x0, x1, x2
#endif
    .word 0x0000000F            # fence, both sets empty
    .word 0x0F00000F            # fence, no successor
    .word 0x00F0000F            # fence, no predecessor
    .2byte 0x0005               # c.nop, imm 1
    .2byte 0x0081               # c.addi x1, 0
    .2byte 0x4005               # c.li x0, 1
    .2byte 0x6005               # c.lui x0, 1
    .2byte 0x800A               # c.mv x0, x2
    .2byte 0x900A               # c.add x0, x2
    .2byte 0x000E               # c.slli x0, 3
    .2byte 0x0082               # c.slli64 x1
    .2byte 0x8001               # c.srli64 x8
    .2byte 0x8401               # c.srai64 x8
    .2byte 0x0001               # c.nop: back to a word boundary
    .2byte 0x0001
    .irp r,1,2,3,4,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    SREG x\r, (32 + \r) * REGB(x5)
    .endr
    la s0, pg
    li a2, -1
    li s1, -1
    .irp r,1,2,3,4,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    LREG x6, \r * REGB(x5)
    LREG x7, (32 + \r) * REGB(x5)
    EQ(x6, x7)
    .endr
    csrr t4, mscratch
    EQ(t4, a2)
    lw t4, 0(s0)
    li t5, WORD
    EQ(t4, t5)

    # scause holds the codes 0-31, with and without the interrupt bit
    li t0, 0
3:  csrw scause, t0
    csrr t1, scause
    EQ(t0, t1)
    li t2, IRQ(0)
    or t2, t2, t0
    csrw scause, t2
    csrr t1, scause
    EQ(t2, t1)
    addi t0, t0, 1
    li t1, 32
    bne t0, t1, 3b

    # interrupts and traps with their own handlers
    la t0, itrap
    csrw mtvec, t0
    la t0, istrap
    csrw stvec, t0

    # tval of ECALL and EBREAK
    TRAPV(MPP_M, 11, TV0, ecall)
    TRAPV(MPP_S, 9, TV0, ecall)
    TRAPV(0, 8, TV0, ecall)
    TRAPB(MPP_M)
    TRAPB(MPP_S)
    TRAPB(0)

    # M mode: each enabling write takes the pending interrupt before the next instruction
    CLR; csrsi mie, SSIP; csrsi mip, SSIP; csrsi mstatus, MIE_
1:  addi a0, a0, 1
    TOOK(1, 1b)
    CLR; csrsi mip, SSIP; csrsi mstatus, MIE_; li t0, SSIP; csrs mie, t0
1:  addi a0, a0, 1
    TOOK(1, 1b)
    CLR; csrsi mie, SSIP; csrsi mstatus, MIE_; csrsi mip, SSIP
1:  addi a0, a0, 1
    TOOK(1, 1b)
    CLR; csrsi mideleg, SSIP; csrsi mie, SSIP; csrsi mip, SSIP; csrsi mstatus, MIE_; csrw mideleg, zero
1:  addi a0, a0, 1
    TOOK(1, 1b)
    # MRET to M (MPIE), and to S where an M interrupt is enabled by the mode
    CLR; csrsi mie, SSIP; csrsi mip, SSIP; MS(MPP_M | MPIE_); la t0, 1f; csrw mepc, t0; mret
1:  addi a0, a0, 1
    TOOK(1, 1b)
    CLR; csrsi mie, SSIP; csrsi mip, SSIP; la s11, 2f; MS(MPP_S); la t0, 1f; csrw mepc, t0; mret
1:  addi a0, a0, 1
    ecall
2:  TOOK(1, 1b)

    # S mode, delegated: SRET, sstatus, sie, sip
    CLR; csrsi mideleg, SSIP; csrsi mie, SSIP; csrsi mip, SSIP
    TO_S(0, 2f)
    li t0, SPIE_ | SPP_
    csrs sstatus, t0
    la t0, 1f
    csrw sepc, t0
    sret
1:  addi a0, a0, 1
    ecall
2:  TOOK(1, 1b)
    CLR; csrsi mideleg, SSIP; csrsi mie, SSIP; csrsi mip, SSIP
    TO_S(0, 2f)
    csrsi sstatus, SIE_
1:  addi a0, a0, 1
    ecall
2:  TOOK(1, 1b)
    CLR; csrsi mideleg, SSIP; csrsi mip, SSIP
    TO_S(SIE_, 2f)
    csrsi sie, SSIP
1:  addi a0, a0, 1
    ecall
2:  TOOK(1, 1b)
    CLR; csrsi mideleg, SSIP; csrsi mie, SSIP
    TO_S(SIE_, 2f)
    csrsi sip, SSIP
1:  addi a0, a0, 1
    ecall
2:  TOOK(1, 1b)

    # WFI woken by the supervisor timer (this core's WFI waits): M taken, M not taken, S taken, S not taken
    CLR
    li t0, -1
#if __riscv_xlen == 32
    csrw 0x15D, t0
#endif
    csrw 0x14D, t0
    STCE
    li t0, 2
    csrs mcounteren, t0
    ARM_TIMER; li t0, STIP; csrs mie, t0; csrsi mstatus, MIE_
    wfi
1:  addi a0, a0, 1
    TOOK(5, 1b)
    CLR; ARM_TIMER; li t0, STIP; csrs mie, t0
    wfi
    addi a0, a0, 1
    csrr t4, mip
    andi t4, t4, STIP
    li t5, STIP
    EQ(t4, t5)
    li t4, 1
    EQ(a0, t4)
    EQ(s10, zero)
    CLR; li t0, STIP; csrs mideleg, t0; ARM_TIMER; li t0, STIP; csrs mie, t0
    TO_S(SIE_, 2f)
    wfi
1:  addi a0, a0, 1
    ecall
2:  TOOK(5, 1b)
    CLR; li t0, STIP; csrs mideleg, t0; ARM_TIMER; li t0, STIP; csrs mie, t0
    TO_S(0, 2f)
    wfi
    addi a0, a0, 1
    csrr s8, sip
    ecall
2:  andi t4, s8, STIP
    li t5, STIP
    EQ(t4, t5)
    li t4, 1
    EQ(a0, t4)
    EQ(s10, zero)
    CLR

    li t3, 1
fail:
    csrw mstatus, zero
    csrw satp, zero
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

    .balign 4
mtrap:
    csrr s5, mstatus
    csrr t0, mcause
    bne t0, s1, fail
    csrr t0, mtval
    bne t0, s2, fail
    csrr t0, mepc
    bne t0, s3, fail
    li s1, -1
    li t0, MPP_M                # resume in M, MPRV clear
    csrw mstatus, t0
    csrw mepc, s4
    mret

# interrupt: record cause, epc, a0 and tval, disable every source; other traps: record and go to M at s11
    .balign 4
itrap:
    csrr s5, mcause
    csrr s4, mtval
    bgez s5, 1f
    mv s6, s5
    mv s9, s4
    csrr s7, mepc
    mv s8, a0
    addi s10, s10, 1
    csrw mie, zero
    mret
1:  li t4, MPP_M
    csrs mstatus, t4
    csrw mepc, s11
    mret
    .balign 4
istrap:
    csrr s6, scause
    csrr s7, sepc
    mv s8, a0
    csrr s9, stval
    addi s10, s10, 1
    csrw sie, zero
    sret

# one page each: the last instruction is a taken branch, or the ECALL; the next VA page does not exist
    .balign 4096
spec_a:
    j 2f
1:  ecall
    .space 4096 - 12
2:  beq zero, zero, 1b
spec_b:
    j 1f
    .space 4096 - 8
1:  ecall

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

    .section .data
    .balign 4096
root:   .space 4096
#if __riscv_xlen == 64
l1:     .space 4096
#endif
l0:     .space 4096
pg:     .word WORD, 0
        .balign 4096
pg2:    .word 0x55667788
        .balign 4096
hregs:  .space 64 * 8

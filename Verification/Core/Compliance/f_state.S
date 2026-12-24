# Directed test: F-extension state (Unpriv ch. 20; Priv §3.1.6.7 mstatus.FS). Runs in M-mode.
# FS = Off: every F opcode (OP-FP, FMADD, FLW, FSW) and each fcsr CSR access is illegal, and FLW/FSW
# make no memory access (a misaligned address still gives illegal-instruction, a store target
# is unchanged, the FPR is unchanged). FS = Clean: FMV.X.W, FCLASS and a flag-free FEQ leave it
# Clean; a flag-raising FEQ, FMV.W.X, FLW and FSGNJ (they write an FPR or raise flags) set Dirty;
# FSW leaves it Clean. rm = DYN with frm = 5, 6, 7 and static rm = 5, 6 trap for every rm-using
# class; valid rm and ops without rm do not. fflags accrue (OR) and fsflags clears them. Overflow, underflow and a
# fused subtract with massive cancellation give the exact result and flags.
# Ends with a store to tohost: 1 = pass, (n << 1) | 1 = check n failed.
# The handler records mcause in s1 and skips the trapping instruction.

#define FS_MASK 0x6000

# check n: run the instructions, expect mcause (0 = no trap)
#define TRAPS(n, cause, ...) li t3, ((n) << 1) | 1; li s1, 0; __VA_ARGS__; li t0, cause; bne s1, t0, fail
# check n: a == b
#define EQ(n, a, b) li t3, ((n) << 1) | 1; bne a, b, fail
# mstatus.FS = v
#define SETFS(v) li t0, FS_MASK; csrc mstatus, t0; li t0, (v) << 13; csrs mstatus, t0
# r = mstatus.FS
#define GETFS(r) csrr r, mstatus; srli r, r, 13; andi r, r, 3
# check n: mstatus.FS == v
#define FSIS(n, v) GETFS(t1); li t2, v; EQ(n, t1, t2)
# check n, n+1, n+2: dynamic rm with frm = 5, 6, 7 traps
#define DYN(n, ...) csrwi frm, 5; TRAPS(n, 2, __VA_ARGS__); csrwi frm, 6; TRAPS((n) + 1, 2, __VA_ARGS__); \
                    csrwi frm, 7; TRAPS((n) + 2, 2, __VA_ARGS__)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, trap
    csrw mtvec, t0
    la a1, buf

    # ---- FS = Off (reset value) ----
    FSIS(1, 0)
    TRAPS(2, 2, fadd.s f3, f1, f2)
    TRAPS(3, 2, fmadd.s f3, f1, f2, f0)
    TRAPS(4, 2, fmv.x.w a0, f1)
    TRAPS(5, 2, fmv.w.x f3, a0)
    TRAPS(6, 2, flw f3, 0(a1))
    TRAPS(7, 2, fsw f3, 0(a1))
    TRAPS(8, 2, csrr t1, fflags)
    TRAPS(9, 2, csrr t1, frm)
    TRAPS(10, 2, csrr t1, fcsr)
    TRAPS(11, 2, csrw fflags, zero)
    TRAPS(12, 2, csrw frm, zero)
    TRAPS(13, 2, csrw fcsr, zero)
    FSIS(14, 0)
    # no memory access: a misaligned address still gives illegal instruction, the store target is unchanged
    TRAPS(15, 2, flw f3, 1(a1))
    TRAPS(16, 2, fsw f3, 1(a1))
    lw t1, 0(a1)
    li t2, 0x12345678
    EQ(17, t1, t2)

    # FLW with FS = Off leaves the FPR unchanged
    SETFS(1)
    li a0, 0x3F800000           # f0 = 1.0
    fmv.w.x f0, a0
    SETFS(0)
    TRAPS(18, 2, flw f0, 4(a1))
    SETFS(2)
    fmv.x.w a2, f0
    li t2, 0x3F800000
    EQ(19, a2, t2)

    # ---- FS = Clean ----
    FSIS(20, 2)
    csrwi fflags, 0
    SETFS(2)
    fmv.x.w a2, f0
    FSIS(21, 2)
    fclass.s a2, f0
    FSIS(22, 2)
    feq.s a2, f0, f0            # no flag
    FSIS(23, 2)
    fsw f0, 8(a1)               # no FPR write
    FSIS(24, 2)
    lw t1, 8(a1)
    li t2, 0x3F800000
    EQ(25, t1, t2)
    fsgnj.s f1, f0, f0          # FPR write
    FSIS(26, 3)
    SETFS(2)
    fmv.w.x f1, a0
    FSIS(27, 3)
    SETFS(2)
    flw f1, 4(a1)
    FSIS(28, 3)
    # flag-raising FEQ (signaling NaN operand -> NV) sets Dirty
    li a0, 0x7F800001
    fmv.w.x f3, a0
    csrwi fflags, 0
    SETFS(2)
    feq.s a2, f3, f3
    FSIS(29, 3)
    csrr t1, fflags
    li t2, 0x10
    EQ(30, t1, t2)

    # ---- reserved rounding modes ----
    SETFS(1)
    li a0, 0x3F800000
    fmv.w.x f1, a0
    fmv.w.x f2, a0
    fmv.w.x f0, a0
    DYN(31, fadd.s f3, f1, f2)
    DYN(34, fsub.s f3, f1, f2)
    DYN(37, fmul.s f3, f1, f2)
    DYN(40, fdiv.s f3, f1, f2)
    DYN(43, fsqrt.s f3, f1)
    DYN(46, fmadd.s f3, f1, f2, f0)
    DYN(49, fmsub.s f3, f1, f2, f0)
    DYN(52, fnmsub.s f3, f1, f2, f0)
    DYN(55, fnmadd.s f3, f1, f2, f0)
    DYN(58, fcvt.w.s a2, f1)
    DYN(61, fcvt.wu.s a2, f1)
    DYN(64, fcvt.s.w f3, a0)
    DYN(67, fcvt.s.wu f3, a0)
#if __riscv_xlen == 64
    DYN(70, fcvt.l.s a2, f1)
    DYN(73, fcvt.lu.s a2, f1)
    DYN(76, fcvt.s.l f3, a0)
    DYN(79, fcvt.s.lu f3, a0)
#endif
    # frm = 7 still on: static valid rm and ops without rm do not trap; frm = 4 (RMM) is valid
    TRAPS(82, 0, fadd.s f3, f1, f2, rtz; fmadd.s f3, f1, f2, f0, rup)
    TRAPS(83, 0, fsgnj.s f3, f1, f2; fmin.s f3, f1, f2; feq.s a2, f1, f2; fclass.s a2, f1; fmv.x.w a2, f1)
    csrwi frm, 4
    TRAPS(84, 0, fadd.s f3, f1, f2; fcvt.w.s a2, f1)
    # static rm = 5, 6 (raw encodings: the assembler accepts only valid rm names; GPR numbers
    # fill the register fields)
    csrwi frm, 0
    TRAPS(85, 2, .insn r 0x53, 5, 0x00, x3, x1, x2)          # fadd.s
    TRAPS(86, 2, .insn r 0x53, 6, 0x00, x3, x1, x2)
    TRAPS(87, 2, .insn r 0x53, 5, 0x0C, x3, x1, x2)          # fdiv.s
    TRAPS(88, 2, .insn r 0x53, 6, 0x2C, x3, x1, x0)          # fsqrt.s
    TRAPS(89, 2, .insn r4 0x43, 5, 0, x3, x1, x2, x0)        # fmadd.s
    TRAPS(90, 2, .insn r4 0x4F, 6, 0, x3, x1, x2, x0)        # fnmadd.s
    TRAPS(91, 2, .insn r 0x53, 5, 0x60, x2, x1, x0)          # fcvt.w.s
    TRAPS(92, 2, .insn r 0x53, 6, 0x68, x3, x1, x0)          # fcvt.s.w
#if __riscv_xlen == 64
    TRAPS(93, 2, .insn r 0x53, 5, 0x60, x2, x1, x2)          # fcvt.l.s (rs2 = 2)
    TRAPS(94, 2, .insn r 0x53, 6, 0x68, x3, x1, x3)          # fcvt.s.lu (rs2 = 3)
#endif

    # ---- fflags accrue (OR) ----
    csrw fcsr, zero
    li a0, 0x3F800000           # f1 = 1.0
    fmv.w.x f1, a0
    li a0, 0x40400000           # f2 = 3.0
    fmv.w.x f2, a0
    fmv.w.x f0, zero            # f0 = +0.0
    li a0, 0x7F800001           # f3 = signaling NaN
    fmv.w.x f3, a0
    feq.s a2, f3, f3            # NV
    csrr t1, fflags
    li t2, 0x10
    EQ(95, t1, t2)
    fdiv.s f4, f1, f2           # 1/3: NX, NV kept
    csrr t1, fflags
    li t2, 0x11
    EQ(96, t1, t2)
    fdiv.s f4, f1, f0           # 1/0: DZ
    csrr t1, fflags
    li t2, 0x19
    EQ(97, t1, t2)
    fadd.s f4, f1, f1           # exact: flags are not overwritten
    csrr t1, fflags
    li t2, 0x19
    EQ(98, t1, t2)
    csrr t1, fcsr
    li t2, 0x19
    EQ(99, t1, t2)
    fsflags a2, zero            # returns the old flags and clears them
    li t2, 0x19
    EQ(100, a2, t2)
    csrr t1, fflags
    EQ(101, t1, zero)

    # ---- overflow and underflow set OF / UF with NX ----
    li a0, 0x7F000000           # f1 = 2^127
    fmv.w.x f1, a0
    fmul.s f4, f1, f1           # +inf
    fmv.x.w a2, f4
    li t2, 0x7F800000
    EQ(102, a2, t2)
    fsflags a2, zero
    li t2, 0x05
    EQ(103, a2, t2)
    li a0, 0x00800000           # f1 = 2^-126
    fmv.w.x f1, a0
    fmul.s f4, f1, f1           # +0
    fmv.x.w a2, f4
    EQ(104, a2, zero)
    fsflags a2, zero
    li t2, 0x03
    EQ(105, a2, t2)

    # ---- massive cancellation: a * a - round(a * a) = 2^-104 for a = 1 + 2^-52, exact ----
    la a1, dbl
    fld f1, 0(a1)
    fmul.d f2, f1, f1
    fsflags zero
    fmsub.d f4, f1, f1, f2
    fsd f4, 8(a1)
    lw t1, 8(a1)
    EQ(106, t1, zero)
    lw t1, 12(a1)
    li t2, 0x39700000
    EQ(107, t1, t2)
    csrr t1, fflags
    EQ(108, t1, zero)
    fmadd.d f5, f1, f1, f1          # no cancellation: a short normalisation shift again
    fsd f5, 8(a1)
    lw t1, 12(a1)
    li t2, 0x40000000               # a * a + a rounds to 2 + 3 * 2^-52
    EQ(109, t1, t2)

    li t3, 1
fail:
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

trap:
    csrr s1, mcause
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret

    .section .tohost, "aw", @progbits
    .globl tohost
    .balign 8
tohost:
    .8byte 0

    .section .data
    .balign 4
buf:
    .word 0x12345678, 0x3F800000, 0x0
    .balign 8
dbl:
    .dword 0x3FF0000000000001, 0

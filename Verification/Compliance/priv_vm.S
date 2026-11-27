# Directed B5.3 test: Sv32 translation (RV32) and "Bare only" (RV64). Every expected trap checks
# mcause, mtval and mepc; the M handler resumes in M at the supplied continuation and every other
# trap fails. tohost = 1 means pass; (n << 1) | 1 identifies the failed check n (checks counted in
# source order). Data cases run in M with MPRV = 1 and MPP = S/U (the effective mode translates);
# fetch, TVM, delegation and SFENCE cases run in real S/U mode.
# Lock-step rule: every page-table store is followed by SFENCE.VMA, every PMP write by
# SFENCE.VMA x0, x0.
# rootA (satp A): VA 0x000000 mega -> PA 0 (RWX, U = 0); VA 0x400000 -> l0a[0] -> pg (ECALL at +0x0,
# data word at +0x10, refetch code at +0x20); other root slots are set per case.
# rootB (satp B): the same mega; l0b[0] (VA 0x400000) -> pg2, l0b[1] (VA 0x401000) -> pg.
#define N li t3, (((__COUNTER__ + 1) << 1) | 1)
#define BNE(a, b) beq a, b, 9f; j fail; 9:
#define EQ(a, b) N; BNE(a, b)
#define READ_EQ(csr, n) csrr t0, csr; li t1, n; EQ(t0, t1)
#define WR(csr, w, r) li t0, w; csrw csr, t0; READ_EQ(csr, r)
#define ARM(cause, addr, epc, resume) N; li s1, cause; mv s2, addr; la s3, epc; la s4, resume
#define MS(v) li t0, v; csrw mstatus, t0

#define V_ 0x01
#define R_ 0x02
#define W_ 0x04
#define X_ 0x08
#define U_ 0x10
#define A_ 0x40
#define D_ 0x80
#define ALL (V_ | R_ | W_ | X_ | A_ | D_)
#define MPRV 0x20000
#define SUM 0x40000
#define MXR 0x80000
#define TVM 0x100000
#define MPP_S 0x800
#define MPP_M 0x1800
#define MS_S (MPRV | MPP_S)
#define MS_U MPRV
#define VAC 0x400000
#define VAD 0x400010

# PTE stores, each followed by SFENCE.VMA: leaf or pointer to a page, or a raw value
#define PUT(tbl, idx) la t0, tbl; sw t1, ((idx) * 4)(t0); sfence.vma
#define LEAF(tbl, idx, page, flags) la t1, page; srli t1, t1, 2; ori t1, t1, flags; PUT(tbl, idx)
#define RAW(tbl, idx, val) li t1, val; PUT(tbl, idx)
#define L0(flags) LEAF(l0a, 0, pg, flags)
#define SATP(root) la t0, root; srli t0, t0, 12; lui t1, 0x80000; or t0, t0, t1; csrw satp, t0

# t1 = VA: the access traps in M under mstatus ms (VF) or succeeds with the value (LDOK, STOK)
#define VF(cause, ms, ...) ARM(cause, t1, 1f, 2f); MS(ms); 1: __VA_ARGS__; j fail; 2:
#define PF(flags, cause, ms, ...) L0(flags); li t1, VAD; VF(cause, ms, __VA_ARGS__)
#define LDOK(ms, val) N; MS(ms); lw t2, 0(t1); csrw mstatus, zero; li t0, val; BNE(t2, t0)
#define STOK(ms, val) N; MS(ms); li t2, val; sw t2, 0(t1); csrw mstatus, zero; \
                      la t0, pg; lw t0, 0x10(t0); BNE(t0, t2)
# fetch at VAC in mode ms (MPP = S or U): pg holds ECALL, so success is cause 9 (S) / 8 (U)
#define FE0(ms, cause, tv) N; li s1, cause; li s2, tv; li s3, VAC; la s4, 1f; \
                           MS(ms); li t0, VAC; csrw mepc, t0; mret; 1:
#define FE(flags, ms, cause, tv) L0(flags); FE0(ms, cause, tv)
# the instruction at 1: runs in S/U mode ms and traps with cause, tval = t1 (INX); an illegal
# instruction has tval 0 (ILL); SOK expects no trap before its ECALL
#define INX(ms, cause, ...) ARM(cause, t1, 1f, 2f); MS(ms); csrw mepc, s3; mret; 1: __VA_ARGS__; j fail; 2:
#define ILL(ms, ...) li t1, 0; INX(ms, 2, __VA_ARGS__)
#define SOK(ms, cause, ...) li t1, 0; ARM(cause, t1, 3f, 2f); MS(ms); la t0, 1f; csrw mepc, t0; mret; \
                            1: __VA_ARGS__; 3: ecall; j fail; 2:
# delegated trap, taken by strap in S (which ECALLs back: cause 9 in M); epc: how t5 gets sepc
#define EPC_STUB la t5, 1b
#define EPC_VAC li t5, VAC
#define DEL(cause, tv, epc, ...) li t0, 1 << cause; csrw medeleg, t0; L0(ALL & ~V_); li t1, VAD; \
    ARM(9, zero, strap_ecall, 2f); MS(MPP_S); la t0, 1f; csrw mepc, t0; mret; 1: __VA_ARGS__; j fail; \
    2: csrw medeleg, zero; li t0, cause; EQ(s8, t0); li t0, tv; EQ(s9, t0); epc; EQ(s10, t5)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li s1, -1

#if __riscv_xlen == 64
    # Bare only: satp stays 0, SUM/MXR/TVM read 0, SFENCE.VMA is illegal, medeleg has no 12/13/15
    li t0, 8 << 60
    csrw satp, t0
    READ_EQ(satp, 0)
    li t0, -1
    csrw mstatus, t0
    csrr t0, mstatus
    li t1, SUM | MXR | TVM
    and t0, t0, t1
    EQ(t0, zero)
    csrw mstatus, zero
    li t0, -1
    csrw sstatus, t0
    csrr t0, sstatus
    li t1, SUM | MXR
    and t0, t0, t1
    EQ(t0, zero)
    csrw sstatus, zero
    li t0, -1
    csrw medeleg, t0
    csrr t0, medeleg
    li t1, 0xB000
    and t0, t0, t1
    EQ(t0, zero)
    csrw medeleg, zero
    ILL(MPP_M, sfence.vma)
    ILL(MPP_S, sfence.vma)
#else
    # satp WARL: ASID reads 0, MODE and PPN read back
    WR(satp, -1, 0x803FFFFF)
    WR(satp, 0x7FFFFFFF, 0x3FFFFF)
    csrw satp, zero

    # Tables
    RAW(rootA, 0, ALL)
    RAW(rootB, 0, ALL)
    LEAF(rootA, 1, l0a, V_)
    LEAF(rootB, 1, l0b, V_)
    L0(ALL)
    LEAF(l0b, 0, pg2, ALL)
    LEAF(l0b, 1, pg, ALL)
    SATP(rootA)

    # Step 2: PTE read access fault (root beyond RAM; PTE read denied by PMP, checked as S)
    li t0, 0x80000020
    csrw satp, t0
    li t1, VAD
    VF(5, MS_S, lw t2, 0(t1))
    VF(7, MS_S, sw zero, 0(t1))
    FE(ALL, MPP_S, 1, VAC)
    SATP(rootA)
    la t0, rootA
    srli t0, t0, 2
    ori t0, t0, 0x1FF               # NAPOT 4 KiB over rootA
    csrw pmpaddr0, t0
    li t0, -1
    csrw pmpaddr1, t0
    li t0, 0x1F18                   # entry 0: no permissions; entry 1: RWX background
    csrw pmpcfg0, t0
    sfence.vma
    li t1, VAD
    VF(5, MS_S, lw t2, 0(t1))
    li t0, 0x1F
    csrw pmpcfg0, t0
    li t0, -1
    csrw pmpaddr0, t0
    csrw pmpaddr1, zero
    sfence.vma

    # Step 3: V = 0 (leaf and level-1 slot), R = 0 W = 1, pointer at level 0
    PF(ALL & ~V_, 13, MS_S, lw t2, 0(t1))
    PF(ALL & ~V_, 15, MS_S, sw zero, 0(t1))
    FE(ALL & ~V_, MPP_S, 12, VAC)
    li t1, 0x1C00000
    VF(13, MS_S, lw t2, 0(t1))
    PF(V_ | W_ | A_ | D_, 13, MS_S, lw t2, 0(t1))
    PF(V_ | W_ | A_ | D_, 15, MS_S, sw zero, 0(t1))
    RAW(rootA, 8, V_ | W_ | A_ | D_)
    li t1, 0x2000000
    VF(13, MS_S, lw t2, 0(t1))
    PF(V_, 13, MS_S, lw t2, 0(t1))

    # Step 3: non-leaf with A, D or U set
    LEAF(rootA, 3, l0a, V_ | A_)
    li t1, 0xC00000
    VF(13, MS_S, lw t2, 0(t1))
    LEAF(rootA, 3, l0a, V_ | D_)
    li t1, 0xC00000
    VF(13, MS_S, lw t2, 0(t1))
    LEAF(rootA, 3, l0a, V_ | U_)
    li t1, 0xC00000
    VF(13, MS_S, lw t2, 0(t1))

    # Step 5: misaligned megapage (PPN[0] != 0); an aligned one translates with the VA offset
    LEAF(rootA, 2, pg, ALL)
    li t1, 0x800000
    VF(13, MS_S, lw t2, 0(t1))
    RAW(rootA, 4, ALL)
    la t1, pg
    li t0, 0x1000010
    add t1, t1, t0
    LDOK(MS_S, 0x11111111)

    # U / S / SUM / MXR (an S fetch from a U page always faults)
    L0(ALL | U_)
    li t1, VAD
    VF(13, MS_S, lw t2, 0(t1))
    LDOK(MS_S | SUM, 0x11111111)
    STOK(MS_S | SUM, 0x21212121)
    PF(ALL, 13, MS_U, lw t2, 0(t1))
    L0(ALL | U_)
    li t1, VAD
    LDOK(MS_U, 0x21212121)
    FE(ALL | U_, MPP_S | SUM, 12, VAC)
    FE(ALL, 0, 12, VAC)
    FE(ALL | U_, 0, 8, 0)
    FE(ALL, MPP_S, 9, 0)
    PF(V_ | X_ | A_, 13, MS_S, lw t2, 0(t1))
    LDOK(MS_S | MXR, 0x21212121)
    VF(15, MS_S | MXR, sw zero, 0(t1))

    # R, W, X per access type; AMO and SC are stores (SC without a reservation too), LR is a load
    PF(V_ | R_ | A_ | D_, 15, MS_S, sw zero, 0(t1))
    VF(15, MS_S, amoadd.w t2, zero, (t1))
    VF(15, MS_S, sc.w t2, zero, (t1))
    FE(V_ | R_ | W_ | A_ | D_, MPP_S, 12, VAC)
    PF(V_ | X_ | A_, 13, MS_S, lr.w t2, (t1))
    L0(V_ | R_ | W_ | A_ | D_)
    li t1, VAD
    STOK(MS_S, 0x31313131)

    # A = 0 faults every access; D = 0 faults a store only
    PF(V_ | R_ | W_ | X_ | D_, 13, MS_S, lw t2, 0(t1))
    PF(V_ | R_ | W_ | X_ | D_, 15, MS_S, sw zero, 0(t1))
    FE(V_ | R_ | W_ | X_ | D_, MPP_S, 12, VAC)
    PF(V_ | R_ | W_ | X_ | A_, 15, MS_S, sw zero, 0(t1))
    LDOK(MS_S, 0x31313131)

    # Leaf PA beyond RAM: access fault 5 / 7 / 1 (the page checks pass)
    RAW(l0a, 0, 0x8000 | ALL)
    li t1, VAD
    VF(5, MS_S, lw t2, 0(t1))
    VF(7, MS_S, sw zero, 0(t1))
    FE0(MPP_S, 1, VAC)
    L0(ALL)

    # MPRV: the effective mode of data accesses is MPP; M fetch is never translated (the megapage
    # has no X here); MPP = M does not translate
    RAW(rootA, 0, V_ | R_ | W_ | A_ | D_)
    li t1, VAD
    LDOK(MS_S, 0x31313131)
    RAW(rootA, 0, ALL)
    li t1, VAD
    VF(5, MPRV | MPP_M, lw t2, 0(t1))

    # satp switch flushes the TLB: the same VA now reaches pg2
    LDOK(MS_S, 0x31313131)
    SATP(rootB)
    li t1, VAD
    LDOK(MS_S, 0x22222222)
    SATP(rootA)

    # LR through VA 0x400010 (rootA), SC through VA 0x401010 (rootB): same PA, so the SC succeeds
    li t1, VAD
    N
    MS(MS_S)
    lr.w t2, (t1)
    SATP(rootB)
    li t1, VAD + 0x1000
    li t2, 0x41414141
    sc.w t4, t2, (t1)
    csrw mstatus, zero
    EQ(t4, zero)
    la t0, pg
    lw t0, 0x10(t0)
    EQ(t0, t2)
    SATP(rootA)

    # TVM: satp and SFENCE.VMA are illegal in S with TVM = 1, legal with TVM = 0 and in M;
    # SFENCE.VMA is illegal in U
    ILL(MPP_S | TVM, csrr t0, satp)
    ILL(MPP_S | TVM, csrw satp, t0)
    ILL(MPP_S | TVM, sfence.vma)
    SOK(MPP_S, 9, csrr t0, satp; csrw satp, t0; sfence.vma)
    csrw satp, zero                 # the code page is not U: run the U case Bare
    ILL(0, sfence.vma)
    SATP(rootA)
    N
    MS(TVM)
    csrr t0, satp
    csrw satp, t0
    sfence.vma t1, t2
    csrw mstatus, zero

    # SFENCE.VMA refetch: S changes the PTE of its own page, the instruction after the SFENCE comes from pg2
    # (the store and the SFENCE are the same in both pages: before the SFENCE either page may be used)
    L0(ALL)
    la t1, pg2
    srli t1, t1, 2
    ori t1, t1, ALL
    N
    li s1, 9
    li s2, 0
    li s3, VAC + 0x2C
    la s4, 1f
    MS(MPP_S)
    li t0, VAC + 0x20
    csrw mepc, t0
    la t0, l0a
    mret
1:  li t0, 2
    EQ(a0, t0)

    # Delegated 13 / 15 / 12 are taken in S: scause, stval, sepc
    DEL(13, VAD, EPC_STUB, lw t2, 0(t1))
    DEL(15, VAD, EPC_STUB, sw zero, 0(t1))
    DEL(12, VAC, EPC_VAC, li t1, VAC; jr t1)
    WR(medeleg, -1, 0x8B3FF)
    csrw medeleg, zero
#endif

    li t3, 1
fail:
    csrw mstatus, zero
    la t0, tohost
    sw t3, 0(t0)
1:  j 1b

mtrap:
    csrr t0, mcause
    bne t0, s1, fail
    csrr t0, mtval
    bne t0, s2, fail
    csrr t0, mepc
    bne t0, s3, fail
    li s1, -1
    li t0, MPP_M                    # resume in M, MPRV clear
    csrw mstatus, t0
    csrw mepc, s4
    mret

    .balign 4
strap:
    csrr s8, scause
    csrr s9, stval
    csrr s10, sepc
strap_ecall:
    ecall

    .section .tohost, "aw", @progbits
    .balign 8
    .globl tohost
tohost:
    .8byte 0

    .section .data
    .balign 4096
rootA:  .space 4096
rootB:  .space 4096
l0a:    .space 4096
l0b:    .space 4096
pg:     ecall
        .balign 16
        .word 0x11111111
        .balign 16
        sw t1, 0(t0)
        sfence.vma
        addi a0, zero, 1
        ecall
        .balign 4096
pg2:    ecall
        .balign 16
        .word 0x22222222
        .balign 16
        sw t1, 0(t0)
        sfence.vma
        addi a0, zero, 2
        ecall
        .balign 4096

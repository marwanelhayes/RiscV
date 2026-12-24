# Directed B5.3 / B5.4 test: Sv32 translation (RV32) and Sv39 / Sv48 / Sv57 (RV64). Every expected trap checks
# mcause, mtval and mepc; the M handler resumes in M at the supplied continuation and every other
# trap fails. tohost = 1 means pass; (n << 1) | 1 identifies the failed check n (checks counted in
# source order). Data cases run in M with MPRV = 1 and MPP = S/U (the effective mode translates);
# fetch, TVM, delegation and SFENCE cases run in real S/U mode.
# Lock-step rule: every page-table store is followed by SFENCE.VMA, every PMP write by
# SFENCE.VMA x0, x0.
# RV32: rootA (satp A): VA 0x000000 mega -> PA 0 (RWX, U = 0); VA 0x400000 -> l0a[0] -> pg (ECALL at +0x0,
# data word at +0x10, refetch code at +0x20); other root slots are set per case.
# rootB (satp B): the same mega; l0b[0] (VA 0x400000) -> pg2, l0b[1] (VA 0x401000) -> pg.
# rootA runs with ASID 1, rootB with ASID 2: a satp write that keeps MODE does not flush the TLB
# (entries are ASID-tagged), so two address spaces never share an ASID (Priv §12.2.1).
# RV64: satp = MODE[63:60] | ASID[59:44] | PPN[43:0], 8-byte PTEs (PPN at [53:10]). The tables are shared
# between the modes, so one walk per mode reaches the same leaves; root39 = tbl2, root48 = tbl3
# (tbl3[0] -> tbl2), root57 = tbl4 (tbl4[0] -> tbl3). Every address is position independent (la): the
# test runs at any 2 MiB-aligned link base, and every PA is derived from pg / _start.
#   VA 0x400000 (VAC)          tbl2[0] -> tbl1; tbl1[2] -> l0a; l0a[0] -> pg (ECALL at +0x0, data at +0x10)
#   identity 2 MiB RWX leaf    tbl2[VPN2(_start)] -> tbl1; tbl1[VPN1(_start)] = leaf over the code and data
#                              (S-mode code, stvec and the delegated handler run at VA = PA)
#   VA 3 << 21 (0x600000)      tbl1[3]  2 MiB   leaf (level 1)   Sv39 Sv48 Sv57
#   VA 3 << 30 (0xC0000000)    tbl2[3]  1 GiB   leaf (level 2)   Sv39 Sv48 Sv57
#   VA 1 << 39                 tbl3[1]  512 GiB leaf (level 3)        Sv48 Sv57
#   VA 1 << 48                 tbl4[1]  256 TiB leaf (level 4)             Sv57
# Superpage leaves point at pg rounded down to the superpage size, so VA offset bits [sh-1:12] pick the PA.
# Spec references (Priv 20250508): satp §12.1.11, Sv39/48/57 PTE format §12.4.1 / §12.5.1 / §12.6.1,
# translation process §12.3.2, PMP matching §3.7.1.1 / §3.7.1.3.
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
#if __riscv_xlen == 64
#define PUT(tbl, idx) la t0, tbl; sd t1, ((idx) * 8)(t0); sfence.vma
#else
#define PUT(tbl, idx) la t0, tbl; sw t1, ((idx) * 4)(t0); sfence.vma
#endif
#define LEAF(tbl, idx, page, flags) la t1, page; srli t1, t1, 2; ori t1, t1, flags; PUT(tbl, idx)
#define RAW(tbl, idx, val) li t1, val; PUT(tbl, idx)
#define L0(flags) LEAF(l0a, 0, pg, flags)
#if __riscv_xlen == 64
// satp = mode | asid | root PPN (also left in t5); the flush covers a mode switch
#define SATP(mode, root, asid) la t0, root; srli t0, t0, 12; li t1, ((mode) << 60) | ((asid) << 44); or t0, t0, t1; \
                               mv t5, t0; csrw satp, t0; sfence.vma
#else
#define SATP(root) la t0, root; srli t0, t0, 12; li t1, 0x80000000 | (ASID_##root << 22); or t0, t0, t1; csrw satp, t0
#define ASID_rootA 1
#define ASID_rootB 2
#endif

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
// misaligned LR / SC / AMO: access fault on an accessible page and on a page beyond RAM; address-misaligned past the
// end of an accessible page and on a page fault of the access type
#define ATOM3(lr_cause, st_cause) VF(lr_cause, MS_S, lr.w t2, (t1)); VF(st_cause, MS_S, sc.w t2, zero, (t1)); \
                                  VF(st_cause, MS_S, amoadd.w t2, zero, (t1))
#define MISATOM L0(ALL); li t1, VAD + 2; ATOM3(5, 7); li t1, VAC + 0xFFE; ATOM3(4, 6); \
                L0(V_ | R_ | A_ | D_); li t1, VAD + 2; ATOM3(5, 6); L0(ALL & ~V_); li t1, VAD + 2; ATOM3(4, 6); \
                RAW(l0a, 0, 0x8000 | ALL); li t1, VAC + 0xFFE; ATOM3(5, 7); L0(ALL)

#if __riscv_xlen == 64
// per-mode driver: c(satp MODE, root table, VA bits)
#define MODES(c) c(8, tbl2, 39); c(9, tbl3, 48); c(10, tbl4, 57)
#define RESET_PG la t0, pg; li t2, 0x11111111; sw t2, 0x10(t0)
// csr write w, read back under mask m (mstatus has read-only neighbours)
#define WRM(csr, w, m) li t0, w; csrw csr, t0; csrr t0, csr; li t1, m; and t0, t0, t1; li t1, (w) & (m); EQ(t0, t1)
// fetch of va in mode ms traps with cause: mtval = mepc = va
#define FEV(ms, cause, va) N; li s1, cause; li s2, va; li s3, va; la s4, 1f; MS(ms); li t0, va; csrw mepc, t0; mret; 1:
// write with an unsupported MODE: satp keeps the legal value in t4 (Priv §12.1.11)
#define BADMODE(bad) li t1, ((bad) << 60) | (0xABCD << 44); la t0, pg; srli t0, t0, 12; or t0, t0, t1; \
                     csrw satp, t0; csrr t0, satp; EQ(t0, t4)
#define WARL(m, root, vb) SATP(m, root, 0x5A5A); mv t4, t5; csrr t0, satp; EQ(t0, t4); \
                          BADMODE(1); BADMODE(2); BADMODE(11); BADMODE(15); \
                          SATP(m, root, 0xFFFF); csrr t0, satp; EQ(t0, t5); \
                          slli t0, t0, 4; srli t0, t0, 48; li t1, 0xFFFF; EQ(t0, t1); \
                          csrw satp, zero; READ_EQ(satp, 0)
// 4 KiB leaf through the whole walk: load, store (physical readback) and S-mode fetch
#define LEAF4K(m, root, vb) SATP(m, root, 1); L0(ALL); RESET_PG; li t1, VAD; LDOK(MS_S, 0x11111111); \
                            STOK(MS_S, 0x21212100 + (m)); FE0(MPP_S, 9, 0)
// aligned superpage (leaf at tbl[idx], size 1 << sh): VA offset [sh-1:0] picks the PA, so the word at
// pg + 0x10 loads; one VA offset bit above RAM must give PA beyond RAM (access fault 5)
#define SP(tbl, idx, sh) RESET_PG; la t1, pg; srli t1, t1, sh; slli t1, t1, (sh) - 2; ori t1, t1, ALL; PUT(tbl, idx); \
                         la t1, pg; li t0, (1 << (sh)) - 1; and t1, t1, t0; li t0, (idx) << (sh); or t1, t1, t0; \
                         addi t1, t1, 0x10; LDOK(MS_S, 0x11111111); \
                         li t0, 1 << ((sh) - 1); add t1, t1, t0; VF(5, MS_S, lw t2, 0(t1))
// misaligned superpage (Priv §12.3.2 step 6): PPN bit 0 set, or only the top bit of the low PPN field set
#define MIS(tbl, idx, sh) RAW(tbl, idx, (1 << ((sh) - 3)) | ALL); li t1, (idx) << (sh); VF(13, MS_S, lw t2, 0(t1)); \
                          VF(15, MS_S, sw zero, 0(t1)); \
                          RAW(tbl, idx, (1 << 10) | ALL); li t1, (idx) << (sh); VF(13, MS_S, lw t2, 0(t1)); \
                          FEV(MPP_S, 12, (idx) << (sh))
// non-canonical VA (bits 63:vb-1 not all equal, Priv §12.4.1): fault before any walk, mtval = the VA
#define NCVA(va) li t1, va; VF(13, MS_S, lw t2, 0(t1)); VF(15, MS_S, sw zero, 0(t1)); FEV(MPP_S, 12, va)
#define NC(m, root, vb) SATP(m, root, 1); NCVA(VAD | (1 << ((vb) - 1))); NCVA(VAD | (1 << 63)); NCVA(VAD | (1 << (vb)))
// leaf PTE with extra high bits hi (N, PBMT, reserved 60:54: no Svnapot / Svpbmt, Priv §12.4.1): page fault
#define BADL(hi) la t1, pg; srli t1, t1, 2; ori t1, t1, ALL; li t0, hi; or t1, t1, t0; PUT(l0a, 0); \
                 li t1, VAD; VF(13, MS_S, lw t2, 0(t1))
#define BADLSF(hi) BADL(hi); VF(15, MS_S, sw zero, 0(t1)); FE0(MPP_S, 12, VAC)
#define BADPTE(m, root, vb) SATP(m, root, 1); BADLSF(1 << 63); BADL(1 << 62); BADL(1 << 61); BADLSF(3 << 61); \
                            BADL(1 << 54); BADL(1 << 57); BADLSF(1 << 60)
// PMP entry 0 = NA4 over the upper 4 bytes of the leaf PTE l0a[0], no permissions; entry 1 = RWX background.
// The 8-byte PTE read overlaps entry 0 partially, so it fails (Priv §3.7.1.3), and the walk raises the
// access fault of the original access type (§12.3.2 step 2): load 5, store 7, fetch 1, mtval = VA.
#define PMPPTE(m, root, vb) SATP(m, root, 1); L0(ALL); \
                            la t0, l0a; addi t0, t0, 4; srli t0, t0, 2; csrw pmpaddr0, t0; \
                            li t0, -1; csrw pmpaddr1, t0; li t0, 0x1F10; csrw pmpcfg0, t0; sfence.vma; \
                            li t1, VAD; VF(5, MS_S, lw t2, 0(t1)); VF(7, MS_S, sw zero, 0(t1)); FE0(MPP_S, 1, VAC); \
                            li t0, 0x1F; csrw pmpcfg0, t0; li t0, -1; csrw pmpaddr0, t0; csrw pmpaddr1, zero; sfence.vma
#define MISATOMS(m, root, vb) SATP(m, root, 1); MISATOM
#define DELS(m, root, vb) SATP(m, root, 1); DEL(13, VAD, EPC_STUB, lw t2, 0(t1)); DEL(15, VAD, EPC_STUB, sw zero, 0(t1)); \
                          DEL(12, VAC, EPC_VAC, li t1, VAC; jr t1)
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li s1, -1

#if __riscv_xlen == 64
    # SUM / MXR / TVM are writable in mstatus, SUM / MXR in sstatus; medeleg reaches 12 / 13 / 15 (WARL)
    WRM(mstatus, SUM, SUM | MXR | TVM)
    WRM(mstatus, MXR, SUM | MXR | TVM)
    WRM(mstatus, TVM, SUM | MXR | TVM)
    csrw mstatus, zero
    WRM(sstatus, SUM, SUM | MXR)
    WRM(sstatus, MXR, SUM | MXR)
    csrw mstatus, zero
    WR(medeleg, -1, 0x8B3FE)
    csrw medeleg, zero

    # TVM: satp and SFENCE.VMA are illegal in S with TVM = 1, legal with TVM = 0 and in M;
    # SFENCE.VMA is illegal in U (satp is Bare here)
    ILL(MPP_S | TVM, csrr t0, satp)
    ILL(MPP_S | TVM, csrw satp, t0)
    ILL(MPP_S | TVM, sfence.vma)
    SOK(MPP_S, 9, csrr t0, satp; csrw satp, t0; sfence.vma)
    SOK(MPP_S, 9, sfence.vma t1, t2)
    ILL(0, sfence.vma)
    N
    MS(TVM)
    csrr t0, satp
    csrw satp, t0
    sfence.vma t1, t2
    csrw mstatus, zero

    # Tables: the chain to the 4 KiB leaf (VAC), then the identity 2 MiB leaf over the code and data
    LEAF(tbl4, 0, tbl3, V_)
    LEAF(tbl3, 0, tbl2, V_)
    LEAF(tbl2, 0, tbl1, V_)
    LEAF(tbl1, 2, l0a, V_)
    L0(ALL)
    la t0, _start
    srli t1, t0, 30
    andi t1, t1, 0x1FF              # VPN2(_start) * 8
    slli t1, t1, 3
    la t4, tbl2
    add t4, t4, t1
    la t1, tbl1
    srli t1, t1, 2
    ori t1, t1, V_
    sd t1, 0(t4)
    sfence.vma
    srli t1, t0, 21
    andi t1, t1, 0x1FF              # VPN1(_start) * 8
    slli t1, t1, 3
    la t4, tbl1
    add t4, t4, t1
    srli t1, t0, 21
    slli t1, t1, 19                 # (PA >> 21 << 21) >> 2 = PPN << 10
    ori t1, t1, ALL
    sd t1, 0(t4)
    sfence.vma

    # satp WARL: an unsupported MODE (1, 2, 11, 15) changes no field; 16 ASID bits and Bare read back
    MODES(WARL)

    # SFENCE.VMA / TVM are covered above; delegated 13 / 15 / 12 are taken in S: scause, stval, sepc
    MODES(DELS)
    csrw medeleg, zero

    # 4 KiB leaf: load, store and fetch through a 3 / 4 / 5-level walk
    MODES(LEAF4K)

    # Misaligned atomics on accessible, read-only and unmapped pages
    MODES(MISATOMS)

    # Every superpage size of the mode, aligned: VA offset bits pick the PA
    SATP(8, tbl2, 1)
    SP(tbl1, 3, 21)
    SP(tbl2, 3, 30)
    SATP(9, tbl3, 1)
    SP(tbl1, 3, 21)
    SP(tbl2, 3, 30)
    SP(tbl3, 1, 39)
    SATP(10, tbl4, 1)
    SP(tbl1, 3, 21)
    SP(tbl2, 3, 30)
    SP(tbl3, 1, 39)
    SP(tbl4, 1, 48)

    # Misaligned superpage at each level: page fault
    SATP(8, tbl2, 1)
    MIS(tbl1, 3, 21)
    MIS(tbl2, 3, 30)
    SATP(9, tbl3, 1)
    MIS(tbl1, 3, 21)
    MIS(tbl2, 3, 30)
    MIS(tbl3, 1, 39)
    SATP(10, tbl4, 1)
    MIS(tbl1, 3, 21)
    MIS(tbl2, 3, 30)
    MIS(tbl3, 1, 39)
    MIS(tbl4, 1, 48)

    # Non-canonical VA: load 13, store 15, fetch 12, mtval = the VA
    MODES(NC)

    # N, PBMT and reserved PTE bits are page faults
    MODES(BADPTE)

    # PMP denying the 8-byte PTE read: access fault of the original access type
    MODES(PMPPTE)
#else
    # satp WARL: MODE, ASID (9 bits) and PPN read back
    WR(satp, -1, 0xFFFFFFFF)
    WR(satp, 0x7FFFFFFF, 0x7FFFFFFF)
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

    # Misaligned atomics on accessible, read-only and unmapped pages
    MISATOM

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

    # satp switch to another ASID: the same VA now reaches pg2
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
    WR(medeleg, -1, 0x8B3FE)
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
#if __riscv_xlen == 64
tbl4:   .space 4096
tbl3:   .space 4096
tbl2:   .space 4096
tbl1:   .space 4096
l0a:    .space 4096
#else
rootA:  .space 4096
rootB:  .space 4096
l0a:    .space 4096
l0b:    .space 4096
#endif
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

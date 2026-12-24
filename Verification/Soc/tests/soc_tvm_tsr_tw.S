# SoC test: tvm_tsr_tw. In S mode, every combination of mstatus.TVM, TW and TSR against satp read and write,
# SFENCE.VMA, SRET and WFI. TVM or TSR set: illegal instruction. TW set: WFI traps as illegal or completes.
# M mode is not affected. Sv32 / Sv39: two identical identity tables, so an S write of satp is visible.
# A probe runs instructions in S, then ECALL; every M trap ends the probe: s1 = mcause, s3 = mepc.
# Fail code = TVM:TW:TSR (bits 10:8) | k. s11 = code base, s7 = combination, s8 / s9 = satp A / B.
#include "soc.h"
#define PROBE(...) la s6, 8f; li t0, 0x1800; csrc mstatus, t0; li t0, 0x800; csrs mstatus, t0; \
    la t0, 7f; csrw mepc, t0; mret; 7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define BAD(k) addi a0, s11, k; j soc_done
#define IS(reg, val, k) li t1, val; beq reg, t1, 9f; BAD(k); 9:
#define SAME(a, b, k) beq a, b, 9f; BAD(k); 9:
# the probe reached its ECALL
#define COMPLETE(k) IS(s1, 9, k); la t1, 6b; SAME(s3, t1, (k) + 1)
# the probe trapped as illegal at its first instruction
#define ILLEGAL(k) IS(s1, 2, k); la t1, 7b; SAME(s3, t1, (k) + 1)
# sel = the mstatus bit of this combination: illegal if set, complete if clear
#define GATED(bit, k) li t1, bit; and t1, t1, s10; bnez t1, 3f; COMPLETE(k); j 4f; 3: ILLEGAL((k) + 2); 4:
#define TSR_ 0x400000
#define TW_  0x200000
#define TVM_ 0x100000
#if __riscv_xlen == 64
#define IDENT_OFF 16
#define SATP_MODE li t1, 8; slli t1, t1, 60
#else
#define IDENT_OFF 0x800
#define SATP_MODE lui t1, 0x80000
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li s11, 0
    li t0, 0x20000000 | 0xCF        # DRAM identity: V R W X A D
    la t1, roota + IDENT_OFF
    SREG t0, 0(t1)
    la t1, rootb + IDENT_OFF
    SREG t0, 0(t1)
    SATP_MODE
    la t0, roota
    srli t0, t0, 12
    or s8, t0, t1
    la t0, rootb
    srli t0, t0, 12
    or s9, t0, t1
    li t0, 2                        # SSI delegated, pending and enabled: WFI has a reason to resume
    csrw mideleg, t0
    csrw mie, t0
    csrs mip, t0

    li s7, 0
combo:
    slli s11, s7, 8
    slli s10, s7, 20                # TVM = bit 20, TW = bit 21, TSR = bit 22
    li t0, TVM_ | TW_ | TSR_
    csrc mstatus, t0
    csrs mstatus, s10
    csrr t2, mstatus
    and t2, t2, t0
    SAME(t2, s10, 1)

    # M mode is not affected
    csrw satp, s8
    csrr t2, satp
    SAME(t2, s8, 2)
    sfence.vma

    li a1, 0x5AD
    PROBE(csrr a1, satp)
    GATED(TVM_, 10)
    li t1, TVM_
    and t1, t1, s10
    bnez t1, 1f
    SAME(a1, s8, 14)
    j 2f
1:  IS(a1, 0x5AD, 15)
2:
    PROBE(csrw satp, s9)
    GATED(TVM_, 20)
    csrr t2, satp
    li t1, TVM_
    and t1, t1, s10
    bnez t1, 1f
    SAME(t2, s9, 24)
    j 2f
1:  SAME(t2, s8, 25)
2:  csrw satp, s8
    sfence.vma

    PROBE(sfence.vma)
    GATED(TVM_, 30)
    PROBE(sfence.vma s8, s9)
    GATED(TVM_, 40)

    # SRET to S at label 5
    li a5, 0x100
    li a1, 0
    li a6, 0x20                     # SPIE = 0: SRET leaves SIE = 0, the pending SSI stays masked
    PROBE(csrc sstatus, a6; csrs sstatus, a5; la t1, 5f; csrw sepc, t1; j 4f; 4: sret; 5: li a1, 1)
    li t1, TSR_
    and t1, t1, s10
    bnez t1, 1f
    COMPLETE(50)
    IS(a1, 1, 52)
    j 2f
1:  IS(s1, 2, 53)
    lw t2, 0(s3)                    # the SRET trapped
    IS(t2, 0x10200073, 54)
    IS(a1, 0, 55)
2:

    # WFI with a locally enabled interrupt pending and globally disabled
    csrci mstatus, 2
    PROBE(wfi)
    li t1, TW_
    and t1, t1, s10
    bnez t1, 1f
    COMPLETE(60)
    j 2f
1:  li t1, 9
    beq s1, t1, 2f
    ILLEGAL(62)
2:
    # TW set and nothing to wake the hart: WFI must end, either way
    li t1, TW_
    and t1, t1, s10
    beqz t1, 2f
    csrw mie, zero
    PROBE(wfi)
    li t1, 9
    beq s1, t1, 1f
    ILLEGAL(70)
1:  li t0, 2
    csrw mie, t0
2:
    addi s7, s7, 1
    li t0, 8
    blt s7, t0, combo

    csrw satp, zero
    sfence.vma
    j test_pass

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s3, mepc
    jr s6
unexp:
    csrr a0, mcause
    addi a0, a0, 2000
    j soc_done
    SOC_TAIL

    .bss
    .balign 4096
roota: .skip 4096
rootb: .skip 4096

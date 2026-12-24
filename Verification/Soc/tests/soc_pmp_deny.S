# SoC test: pmp_deny. PMP entry 0 gives a 4 KiB page each legal R/W/X combination: S and U accesses outside it
# fault (fetch 1, load 5, store 7) and change nothing, M is not checked while the entry is unlocked. An address no
# entry matches is denied to S and U only. Locked entries deny M and ignore writes to their configuration and
# address registers, and a locked TOR entry also locks the address below it.
# A probe runs instructions in a mode, then ECALL; every M trap ends the probe: s1 = mcause, s2 = mtval, s3 = mepc.
# Fail codes in the permission loop: perm << 8 | mode << 6 | k. s11 = code base, s7 = perm, s0 = page.
#include "soc.h"
#define PROBE(m, ...) la s6, 8f; li t0, 0x1800; csrc mstatus, t0; li t0, (m) << 11; csrs mstatus, t0; \
    la t0, 7f; csrw mepc, t0; mret; 7: __VA_ARGS__; 6: ecall; 8: la s6, unexp
#define BAD(k) addi a0, s11, k; j soc_done
#define IS(reg, val, k) li t1, val; beq reg, t1, 9f; BAD(k); 9:
#define SAME(a, b, k) beq a, b, 9f; BAD(k); 9:
#define COMPLETE(m, k) IS(s1, 8 + (m), k); la t1, 6b; SAME(s3, t1, (k) + 1)
# fault c at instruction pc with mtval = addr register
#define FAULT(c, addr, pc, k) IS(s1, c, k); SAME(s2, addr, (k) + 1); la t1, pc; SAME(s3, t1, (k) + 2)
#define RET 0x00008067
#define WORD 0x11223344
#define NAPOT_4K(reg, sym) la reg, sym; srli reg, reg, 2; ori reg, reg, 0x1FF
#if __riscv_xlen == 64
#define BG_CFG_CSR pmpcfg2
#define BG_SHIFT 56
#else
#define BG_CFG_CSR pmpcfg3
#define BG_SHIFT 24
#endif
# every access of the region page at s0 from mode m under perm s7
#define ALL_ACCESS(m) \
    li s11, (m) << 6; slli t1, s7, 8; or s11, s11, t1; \
    li a1, 0x5AD; PROBE(m, lw a1, 8(s0)); \
    andi t1, s7, 1; beqz t1, 3f; COMPLETE(m, 1); IS(a1, WORD, 3); j 4f; \
    3: IS(s1, 5, 4); addi t2, s0, 8; SAME(s2, t2, 5); IS(a1, 0x5AD, 6); 4: \
    PROBE(m, sw a2, 12(s0)); \
    andi t1, s7, 2; beqz t1, 3f; COMPLETE(m, 29); lw t2, 12(s0); SAME(t2, a2, 7); sw zero, 12(s0); j 4f; \
    3: IS(s1, 7, 8); addi t2, s0, 12; SAME(s2, t2, 9); lw t2, 12(s0); IS(t2, 0, 10); 4: \
    addi a3, s0, 8; li a1, 0x5AD; PROBE(m, amoswap.w a1, a2, (a3)); \
    andi t1, s7, 2; beqz t1, 3f; COMPLETE(m, 31); IS(a1, WORD, 11); lw t2, 8(s0); SAME(t2, a2, 12); \
    li t2, WORD; sw t2, 8(s0); j 4f; \
    3: IS(s1, 7, 13); SAME(s2, a3, 14); IS(a1, 0x5AD, 15); lw t2, 8(s0); IS(t2, WORD, 16); 4: \
    li a1, 0x5AD; PROBE(m, lr.w a1, (a3); sc.w a4, a2, (a3)); \
    andi t1, s7, 1; beqz t1, 2f; andi t1, s7, 2; beqz t1, 3f; \
    COMPLETE(m, 33); li t2, WORD; sw t2, 8(s0); j 4f; \
    2: IS(s1, 5, 17); SAME(s2, a3, 18); la t1, 7b; SAME(s3, t1, 19); j 4f; \
    3: IS(s1, 7, 20); SAME(s2, a3, 21); la t1, 7b + 4; SAME(s3, t1, 22); lw t2, 8(s0); IS(t2, WORD, 23); 4: \
    li a5, 0; PROBE(m, jalr ra, 0(s0)); \
    andi t1, s7, 4; beqz t1, 3f; COMPLETE(m, 24); j 4f; \
    3: IS(s1, 1, 26); SAME(s2, s0, 27); SAME(s3, s0, 28); 4:

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la s6, unexp
    la t0, mtrap
    csrw mtvec, t0
    li s11, 0
    li a2, -1
    NAPOT_4K(t0, region)
    csrw pmpaddr0, t0
    li t0, -1
    csrw pmpaddr15, t0              # background: all memory RWX
    li t0, 0x1F
    slli t0, t0, BG_SHIFT
    csrw BG_CFG_CSR, t0
    la s0, region

    li s7, 0
perm:
    li t0, 0x2                      # W without R is reserved
    andi t1, s7, 3
    beq t0, t1, next_perm
    ori t0, s7, 0x18                # entry 0: NAPOT, unlocked
    csrw pmpcfg0, t0
    sfence.vma
    ALL_ACCESS(1)
    ALL_ACCESS(0)
    # M is not checked by an unlocked entry
    slli s11, s7, 8
    lw t2, 8(s0)
    IS(t2, WORD, 200)
    sw t2, 8(s0)
    jalr ra, 0(s0)
next_perm:
    addi s7, s7, 1
    li t0, 8
    blt s7, t0, perm

    # no matching entry: S and U fail, M succeeds. Entry 15 shrinks to the 32 MiB that hold the program
    li s11, 0x800
    li t0, (0x80000000 >> 2) | ((1 << 22) - 1)
    csrw pmpaddr15, t0
    sfence.vma
    li s0, 0x83000000
    li t0, RET
    sw t0, 0(s0)
    fence.i
    .set n, 0
    .irp m, 1, 0
    PROBE(\m, lw a1, 0(s0))
    FAULT(5, s0, 7b, n + 1)
    PROBE(\m, sw a2, 0(s0))
    FAULT(7, s0, 7b, n + 4)
    PROBE(\m, jalr ra, 0(s0))
    IS(s1, 1, n + 7)
    SAME(s3, s0, n + 8)
    .set n, n + 16
    .endr
    lw t2, 0(s0)
    IS(t2, RET, 40)
    jalr ra, 0(s0)
    li t0, -1
    csrw pmpaddr15, t0
    sfence.vma

    # locked entries: 1 NAPOT R over region, 2 OFF, 4 TOR R over region3 (entry 3 is its lower bound)
    li s11, 0x900
    la s0, region
    la s4, region3
    csrw pmpcfg0, zero
    csrw pmpaddr0, zero
    NAPOT_4K(t0, region)
    csrw pmpaddr1, t0
    li t0, 0x1234
    csrw pmpaddr2, t0
    srli t0, s4, 2
    csrw pmpaddr3, t0
    addi t0, t0, 1024
    csrw pmpaddr4, t0
    li t0, 0x00809900               # entry 1 = L NAPOT R, entry 2 = L OFF
#if __riscv_xlen == 64
    li t1, 0x89                     # entry 4 = L TOR R
    slli t1, t1, 32
    or t0, t0, t1
    csrw pmpcfg0, t0
#else
    csrw pmpcfg0, t0
    li t0, 0x89
    csrw pmpcfg1, t0
#endif
    sfence.vma
    csrr s5, pmpaddr1
    csrr s7, pmpaddr2
    csrr s8, pmpaddr3
    csrr s9, pmpaddr4
    csrr s10, pmpcfg0

    # writes are ignored
    csrw pmpcfg0, zero
    csrr t2, pmpcfg0
    SAME(t2, s10, 1)
    li t0, 0x07070707               # unlocked bytes change, locked bytes do not
    csrw pmpcfg0, t0
    csrr t2, pmpcfg0
    li t0, 0x00FFFF00
    and t2, t2, t0
    IS(t2, 0x00809900, 2)
    csrw pmpcfg0, zero
#if __riscv_xlen == 32
    csrw pmpcfg1, zero
    csrr t2, pmpcfg1
    IS(t2, 0x89, 3)
#endif
    csrw pmpaddr1, zero
    csrw pmpaddr2, zero
    csrw pmpaddr3, zero
    csrw pmpaddr4, zero
    csrr t2, pmpaddr1
    SAME(t2, s5, 4)
    csrr t2, pmpaddr2
    SAME(t2, s7, 5)
    csrr t2, pmpaddr3
    SAME(t2, s8, 6)
    csrr t2, pmpaddr4
    SAME(t2, s9, 7)
    csrw pmpaddr0, a2               # an unlocked address still changes
    csrr t2, pmpaddr0
    bnez t2, 1f
    BAD(8)
1:  csrw pmpaddr0, zero
    sfence.vma

    # M is denied by the locked entries
    li a1, 0
    PROBE(3, lw a1, 8(s0))
    COMPLETE(3, 10)
    IS(a1, WORD, 12)
    addi a3, s0, 8
    PROBE(3, sw a2, 0(a3))
    FAULT(7, a3, 7b, 13)
    PROBE(3, amoswap.w a1, a2, (a3))
    FAULT(7, a3, 7b, 16)
    PROBE(3, jalr ra, 0(s0))
    IS(s1, 1, 19)
    SAME(s2, s0, 20)
    SAME(s3, s0, 21)
    lw t2, 8(s0)
    IS(t2, WORD, 22)
    PROBE(3, lw a1, 0(s4))
    COMPLETE(3, 23)
    PROBE(3, sw a2, 0(s4))
    FAULT(7, s4, 7b, 25)
    lw t2, 0(s4)
    IS(t2, RET, 28)
    # and so are S and U
    PROBE(1, sw a2, 0(s4))
    FAULT(7, s4, 7b, 30)
    PROBE(0, jalr ra, 0(s4))
    IS(s1, 1, 33)
    SAME(s3, s4, 34)
    j test_pass

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s2, mtval
    csrr s3, mepc
    jr s6
unexp:
    csrr a0, mcause
    addi a0, a0, 1800
    j soc_done
    SOC_TAIL

    .data
    .balign 4096
region:  ret
    .word 0
    .word WORD
    .word 0
    .balign 4096
region3: ret
    .balign 4096

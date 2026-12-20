# SoC test 11: vm_demand. Demand paging as an OS does it: an S-mode trap handler fills in a leaf PTE and
# SRETs to the faulting instruction, which retries. Sv32 at XLEN 32, Sv39 at XLEN 64 (same source).
# Every trap checks scause, stval and sepc, and the trap count is checked at each step and at the end.
# Svade (Priv §12.3.2, address translation process): a leaf with A = 0, or a store to a leaf with D = 0, raises
# a page fault; the handler sets the bit and runs SFENCE.VMA with the faulting address.
#   step 2  load  VA_D  (invalid PTE)        -> scause 13, stval VA_D, handler maps PA1 with A = 1, D = 0 -> load = V1
#   step 3  store VA_D  (leaf D = 0)         -> scause 15, stval VA_D, handler sets D -> store visible through VA_D2
#   step 4  jump  VA_X  (invalid PTE)        -> scause 12, stval VA_X, sepc VA_X, handler maps X-only page with `ret`
#   step 5  remap VA_D to PA2, SFENCE.VMA va -> load = V2 (no trap)
#   step 6  S load of a U page, SUM = 0      -> scause 13, stval VA_U, skipped; SUM = 1 -> load = V3
# Only architecturally defined behaviour: every PTE change is followed by SFENCE.VMA (Priv §12.2.1).
#include "soc.h"
#define VA_D   0xC0000000                  /* kernel-style window, VPN[1] = 0x300 (Sv32) / VPN[2] = 3 (Sv39) */
#define VA_D2  0xC0001000
#define VA_X   0xC0002000
#define VA_U   0xC0003000
#define V1     0x1234ABCD
#define V2     0x2468ACE0
#define V3     0x0BADF00D
#define VST    0x5A5A1234
#define SUM    0x40000                     /* sstatus.SUM, bit 18 */
#define F_V    0x01
#define F_RW   0x06
#define F_X    0x08
#define F_U    0x10
#define F_A    0x40
#define F_D    0x80
#if __riscv_xlen == 64
#define WIN_OFF   24                       /* root[3] */
#define IDENT_OFF 16                       /* root[2] = 0x8000_0000 gigapage */
#define SATP_MODE li t1, 8; slli t1, t1, 60  /* Sv39 */
#else
#define WIN_OFF   0xC00                    /* root[0x300] */
#define IDENT_OFF 0x800                    /* root[0x200] = 0x8000_0000 megapage */
#define SATP_MODE lui t1, 0x80000          /* Sv32 */
#endif
# PTE = PPN << 10 = PA >> 2 for a 4 KiB-aligned PA, plus the flag byte
#define PTE_OF(reg, sym, flags) la reg, sym; srli reg, reg, 2; ori reg, reg, flags
# expected trap n: s5 = n, scause = cause, stval = va register, sepc = pc register (t0 is scratch)
#define CHK_TRAP(n, cause, va, pc, code) \
    li t0, n; CHK_EQ(s5, t0, code); \
    li t0, cause; CHK_EQ(s1, t0, (code) + 1); \
    CHK_EQ(s2, va, (code) + 2); \
    CHK_EQ(s3, pc, (code) + 3)

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    # M: unexpected M-mode trap fails with 64 + mcause
    la t0, m_unexp
    csrw mtvec, t0
    la t0, s_trap
    csrw stvec, t0
    li t0, (1 << 12) | (1 << 13) | (1 << 15)
    csrw medeleg, t0                       # instruction / load / store page faults to S
    li t0, -1
    csrw mcounteren, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0                       # NAPOT, all memory, RWX for S/U
    li s5, 0
    # page tables (bss, zero): root[0] = PA 0 RW (finisher for the exit), root[ident] = DRAM RWX, window -> l0
    li t0, F_V | F_RW | F_A | F_D
    la t1, root
    SREG t0, 0(t1)
    li t0, 0x20000000 | F_V | F_RW | F_X | F_A | F_D
    la t1, root + IDENT_OFF
    SREG t0, 0(t1)
#if __riscv_xlen == 64
    PTE_OF(t0, l1, F_V)
    la t1, root + WIN_OFF
    SREG t0, 0(t1)
    PTE_OF(t0, l0, F_V)
    la t1, l1
    SREG t0, 0(t1)
#else
    PTE_OF(t0, l0, F_V)
    la t1, root + WIN_OFF
    SREG t0, 0(t1)
#endif
    PTE_OF(t0, pa1, F_V | F_RW | F_A | F_D) # VA_D2: second mapping of PA1
    la t1, l0 + REGB
    SREG t0, 0(t1)
    PTE_OF(t0, pa3, F_V | F_RW | F_U | F_A | F_D)  # VA_U: user page
    la t1, l0 + 3 * REGB
    SREG t0, 0(t1)
    # MRET to S
    li t0, 0x1800
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    la t0, s_entry
    csrw mepc, t0
    mret

s_entry:
    # step 1: satp on (root in DRAM), identity map keeps the code, tables and finisher reachable
    la t0, root
    srli t0, t0, 12
    SATP_MODE
    or t0, t0, t1
    csrw satp, t0
    sfence.vma
    li s0, VA_D
    # step 2: load from an invalid PTE
    li s4, 1
    li t1, 0
f2: lw t1, 0(s0)
    la t2, f2
    CHK_TRAP(1, 13, s0, t2, 10)
    li t3, V1
    CHK_EQ(t1, t3, 14)
    # step 3: store to the A = 1, D = 0 leaf (Svade)
    li s4, 2
    li t1, VST
f3: sw t1, 0(s0)
    la t2, f3
    CHK_TRAP(2, 15, s0, t2, 20)
    li s6, VA_D2
    lw t3, 0(s6)
    CHK_EQ(t3, t1, 24)
    lw t3, 0(s0)
    CHK_EQ(t3, t1, 25)
    # step 4: jump to an invalid PTE, handler maps a page holding `ret`
    li s4, 3
    li s6, VA_X
f4: jalr ra, 0(s6)
    CHK_TRAP(3, 12, s6, s6, 30)
    # step 5: remap VA_D to PA2; the stale translation must not be used after SFENCE.VMA
    PTE_OF(t0, pa2, F_V | F_RW | F_A | F_D)
    la t1, l0
    SREG t0, 0(t1)
    sfence.vma s0, zero
    lw t1, 0(s0)
    li t3, V2
    CHK_EQ(t1, t3, 40)
    li t0, 3
    CHK_EQ(s5, t0, 41)
    # step 6: S access to a U page, SUM = 0 faults (skipped), SUM = 1 succeeds
    li s4, 4
    li s6, VA_U
    li t0, SUM
    csrc sstatus, t0
    li t1, 0
f6: lw t1, 0(s6)
    la t2, f6
    CHK_TRAP(4, 13, s6, t2, 50)
    CHK_EQ(t1, zero, 54)
    li t0, SUM
    csrs sstatus, t0
    lw t1, 0(s6)
    li t3, V3
    CHK_EQ(t1, t3, 55)
    li t0, 4
    CHK_EQ(s5, t0, 56)
    j test_pass

# S page-fault handler: s1 = scause, s2 = stval, s3 = sepc, s5 += 1; s4 selects the repair
s_trap:
    csrr s1, scause
    csrr s2, stval
    csrr s3, sepc
    addi s5, s5, 1
    li t4, 1
    beq s4, t4, h_map
    li t4, 2
    beq s4, t4, h_dirty
    li t4, 3
    beq s4, t4, h_exec
    addi t4, s3, 4                         # 4: no repair, skip the faulting instruction
    csrw sepc, t4
    sret
h_map:                                     # l0[0] = PA1, V R W A, D = 0
    PTE_OF(t4, pa1, F_V | F_RW | F_A)
    la t5, l0
    SREG t4, 0(t5)
    sfence.vma s2, zero
    sret
h_dirty:                                   # l0[0] |= D
    la t5, l0
    LREG t4, 0(t5)
    ori t4, t4, F_D
    SREG t4, 0(t5)
    sfence.vma s2, zero
    sret
h_exec:                                    # l0[2] = stub page, V X A (execute-only)
    PTE_OF(t4, stub, F_V | F_X | F_A)
    la t5, l0 + 2 * REGB
    SREG t4, 0(t5)
    sfence.vma s2, zero
    sret

m_unexp:
    csrr a0, mcause
    addi a0, a0, 64
    j soc_done
    SOC_TAIL

    .data
    .balign 4096
pa1:  .word V1
    .balign 4096
pa2:  .word V2
    .balign 4096
pa3:  .word V3
    .balign 4096
stub: ret
    .balign 4096
    .bss
    .balign 4096
root: .skip 4096
l1:   .skip 4096
l0:   .skip 4096

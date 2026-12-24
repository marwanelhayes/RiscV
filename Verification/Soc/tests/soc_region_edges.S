# soc_region_edges (M mode). First and last location of each region answers without a trap; one step
# outside a region raises an access fault (load 5, store 7, mtval = address) exactly once. The PLIC
# window ends where the UART begins, so that edge is two hits. Then: AMO and LR at the last CLINT word
# fault 7 / 5, a fetch from the CLINT faults 1, and a leaf PTE whose physical page lies above 32 bits
# faults by the original access type (load 5, store 7, AMO 7, fetch 1). The low 32 bits of that page
# address are the DRAM base, so a truncated address would succeed instead.
#include "soc.h"

#define HIT(op, addr, code) \
    li s0, addr; \
    li s5, 0; \
    op t1, 0(s0); \
    CHK_EQ(s5, zero, code)

#define MISS(op, addr, cause, code) \
    li s0, addr; \
    li s5, 0; \
    op t1, 0(s0); \
    li t0, 1; \
    CHK_EQ(s5, t0, code); \
    li t0, cause; \
    CHK_EQ(s1, t0, (code) + 1); \
    CHK_EQ(s2, s0, (code) + 2)

# The trap state after one access at the address in s0
#define CHK_FAULT(cause, code) \
    li t0, 1; \
    CHK_EQ(s5, t0, code); \
    li t0, cause; \
    CHK_EQ(s1, t0, (code) + 1); \
    CHK_EQ(s2, s0, (code) + 2)

#define MPRV_S   li t0, 0x20800; csrs mstatus, t0; li t0, 0x1000; csrc mstatus, t0     # MPRV = 1, MPP = S
#define MPRV_OFF li t0, 0x20000; csrc mstatus, t0

#define VA_HI    0x40000000                 /* leaf PA = 0x1_8000_0000 */
#define VA_OK    0xC0000000                 /* leaf PA = 0x8000_0000 */
#define LEAF_HI  0x600000CF                 /* D A X W R V, PPN = 0x180000 */
#define LEAF_OK  0x200000CF                 /* D A X W R V, PPN = 0x080000 */
#if __riscv_xlen == 64
#define OFF_HI   8
#define OFF_OK   24
#define VA_TOP   0x80000000                 /* leaf PA with the highest PPN bit set */
#define OFF_TOP  16
#else
#define OFF_HI   0x400
#define OFF_OK   0xC00
#endif

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap_skip
    csrw mtvec, t0

    # ROM: 0x1000 .. 0x1FFF, read-only; the first instruction is csrr a0, mhartid
    HIT(lbu, ROM_BASE, 1)
    li t0, 0x73
    CHK_EQ(t1, t0, 2)
    HIT(lbu, 0x1FFF, 3)
    MISS(sb,  0x1FFF, 7, 10)
    MISS(lbu, 0x0FFF, 5, 13)
    MISS(sb,  0x0FFF, 7, 16)
    MISS(lbu, 0x2000, 5, 19)
    MISS(sb,  0x2000, 7, 22)

    # finisher: 4 KiB; a read changes nothing
    HIT(lbu, FIN_BASE, 25)
    HIT(lbu, FIN_BASE + 0xFFF, 26)

    # CLINT: 64 KiB; the last word is unmapped inside the device and reads 0
    HIT(lw, CLINT_BASE, 30)
    HIT(lw, CLINT_BASE + 0xFFFC, 31)
    CHK_EQ(t1, zero, 32)
    MISS(lbu, CLINT_BASE - 1, 5, 33)
    MISS(sb,  CLINT_BASE - 1, 7, 36)
    MISS(lbu, CLINT_BASE + 0x10000, 5, 39)
    MISS(sb,  CLINT_BASE + 0x10000, 7, 42)

    # PLIC: 64 MiB, followed directly by the UART
    HIT(lw, PLIC_BASE, 50)
    HIT(lw, PLIC_BASE + 0x3FFFFFC, 51)
    MISS(lbu, PLIC_BASE - 1, 5, 52)
    MISS(sb,  PLIC_BASE - 1, 7, 55)

    # UART: first byte, last register, last byte; past the 256-byte region
    HIT(lbu, UART_BASE, 60)
    HIT(lbu, UART_BASE + 7, 61)
    HIT(lbu, UART_BASE + 0xFF, 68)
    MISS(lbu, UART_BASE + 0x100, 5, 62)
    MISS(sb,  UART_BASE + 0x100, 7, 65)

    # DRAM: 64 MiB
    HIT(lbu, DRAM_BASE, 70)
    li s0, DRAM_BASE + DRAM_SIZE - 1
    li s5, 0
    li t2, 0x5A
    sb t2, 0(s0)
    lbu t1, 0(s0)
    CHK_EQ(s5, zero, 71)
    CHK_EQ(t1, t2, 72)
    MISS(lbu, DRAM_BASE - 1, 5, 73)
    MISS(sb,  DRAM_BASE - 1, 7, 76)
    MISS(lbu, DRAM_BASE + DRAM_SIZE, 5, 79)
    MISS(sb,  DRAM_BASE + DRAM_SIZE, 7, 82)

    # AMO and LR at the last CLINT word
    li s0, CLINT_BASE + 0xFFFC
    li s5, 0
    li t2, 1
    amoadd.w t1, t2, (s0)
    CHK_FAULT(7, 90)
    li s5, 0
    lr.w t1, (s0)
    CHK_FAULT(5, 93)

    # fetch from the CLINT (ra = return address left by jalr)
    la t0, ftrap
    csrw mtvec, t0
    li s0, CLINT_BASE
    li s5, 0
    jalr ra, 0(s0)
    CHK_FAULT(1, 96)

    # physical page above 32 bits
    la t0, mtrap_skip
    csrw mtvec, t0
    la t1, root
    li t0, LEAF_HI
    li t2, OFF_HI
    add t2, t2, t1
    SREG t0, 0(t2)
    li t0, LEAF_OK
    li t2, OFF_OK
    add t2, t2, t1
    SREG t0, 0(t2)
#if __riscv_xlen == 64
    li t0, (1 << 53) | LEAF_OK
    SREG t0, OFF_TOP(t1)
    li t0, 8
    slli t0, t0, 60                 # Sv39
#else
    lui t0, 0x80000                 # Sv32
#endif
    srli t1, t1, 12
    or t0, t0, t1
    csrw satp, t0
    sfence.vma

    # control: the in-range leaf translates
    li s6, DRAM_BASE
    lw s7, 0(s6)
    li s0, VA_OK
    li s5, 0
    MPRV_S
    lw t1, 0(s0)
    MPRV_OFF
    CHK_EQ(s5, zero, 100)
    CHK_EQ(t1, s7, 101)

    li s0, VA_HI
    li s5, 0
    MPRV_S
    lw t1, 0(s0)
    MPRV_OFF
    CHK_FAULT(5, 102)
    li s5, 0
    MPRV_S
    sw t1, 0(s0)
    MPRV_OFF
    CHK_FAULT(7, 105)
    li s5, 0
    MPRV_S
    amoadd.w t1, t1, (s0)
    MPRV_OFF
    CHK_FAULT(7, 108)
#if __riscv_xlen == 64
    li s0, VA_TOP
    li s5, 0
    MPRV_S
    lw t1, 0(s0)
    MPRV_OFF
    CHK_FAULT(5, 111)
    li s0, VA_HI
#endif

    # fetch: mret to S at the virtual address
    la t0, ftrap
    csrw mtvec, t0
    li s5, 0
    li t0, 0x1800
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    la ra, back
    csrw mepc, s0
    mret
back:
    CHK_FAULT(1, 114)
    lw t1, 0(s6)                    # no faulting store reached DRAM
    CHK_EQ(t1, s7, 117)
    j test_pass

ftrap:
    csrr s1, mcause
    csrr s2, mtval
    addi s5, s5, 1
    li t6, 0x1800
    csrs mstatus, t6                # MPP = M
    csrw mepc, ra
    mret
    M_TRAP_SKIP
    SOC_TAIL

    .bss
    .balign 4096
root: .skip 4096

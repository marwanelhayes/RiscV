# soc_region_access. Every kind of access to every region of the map, in M mode and, through mstatus.MPRV, with the
# rights of S and U. Loads and stores work on the devices and the DRAM; the ROM takes no store; atomics and LR/SC work
# in the DRAM only; an address that belongs to no device faults; code runs from the ROM and the DRAM only.
#include "soc.h"
#define MPRV 0x20000
#define MPP  0x1800

# one access with the rights of mode s7 (an mstatus.MPP value), expected cause (0 = none)
#define PROBE(cause, ...) \
    addi s8, s8, 1; \
    li s1, 0; \
    li t1, MPP; \
    csrc mstatus, t1; \
    csrs mstatus, s7; \
    li t1, MPRV; \
    csrs mstatus, t1; \
    __VA_ARGS__; \
    li t1, MPRV; \
    csrc mstatus, t1; \
    li t0, cause; \
    bne s1, t0, wrong; \
    beqz t0, 9f; \
    bne s2, a0, wrong; \
9:

#define REGION(addr, load, store, atomic, reserve) \
    li a0, addr; \
    PROBE(load, lw a2, 0(a0)); \
    PROBE(store, sw zero, 0(a0)); \
    PROBE(atomic, amoadd.w a2, zero, (a0)); \
    PROBE(reserve, lr.w a2, (a0)); \
    PROBE(atomic, sc.w a2, zero, (a0))

#define NO_FETCH(addr) \
    addi s8, s8, 1; \
    li a0, addr; \
    li s1, 0; \
    la s3, 8f; \
    jr a0; \
8:  li t0, 1; \
    bne s1, t0, wrong; \
    bne s2, a0, wrong

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li t0, -1
    csrw pmpaddr0, t0
    li t0, 0x1F
    csrw pmpcfg0, t0
    li s5, 0
    li s7, MPP
    li s8, 0

modes:
    REGION(ROM_BASE,             0, 7, 7, 5)
    REGION(FINISHER_BASE + 8,    0, 0, 7, 5)
    REGION(CLINT_MSIP,           0, 0, 7, 5)
    REGION(PLIC_THRESHOLD(0),    0, 0, 7, 5)
    REGION(UART_BASE + 4,        0, 0, 7, 5)
    REGION(0x00300000,           5, 7, 7, 5)
    REGION(0x50000000,           5, 7, 7, 5)
    REGION(DRAM_BASE + 0x100000, 0, 0, 0, 0)
    beqz s7, 1f                    # M, then S, then U
    li t0, 0x800
    srli s7, s7, 1
    and s7, s7, t0
    j modes

1:  NO_FETCH(FINISHER_BASE)
    NO_FETCH(CLINT_BASE)
    NO_FETCH(PLIC_BASE)
    NO_FETCH(UART_BASE)
    NO_FETCH(0x00300000)
    NO_FETCH(0x50000000)
    j test_pass

wrong:
    mv a0, s8                      # the number of the failing access
    j soc_done

    .balign 4
mtrap:
    csrr s1, mcause
    csrr s2, mtval
    addi s5, s5, 1
    csrr t6, mepc
    addi t6, t6, 4
    li t5, 1
    bne s1, t5, 1f
    mv t6, s3                      # a fetch fault returns to the caller
1:  csrw mepc, t6
    mret
    SOC_TAIL

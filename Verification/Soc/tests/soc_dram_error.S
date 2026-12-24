# soc_dram_error. The bench makes the page at 0x8380_0000 answer every access with an error response. Load, store,
# AMO, LR and fetch must take the access fault of their type with the address in mtval, twice in a row (no
# faulty line stays in a cache), and the words next to the page must work. Then lines filled with the window closed
# are written back into SLVERR and DECERR: the write-back error is dropped, so the program goes on without a trap.
# Each mark sent on the UART asks the bench to change the window; the bench answers with one byte.
#include "soc.h"
#define ERR_PAGE 0x83800000

# send the mark c and wait for the byte of the bench
#define SYNC(c) li t0, UART_BASE; li t1, c; sb t1, U_THR(t0); 7: lbu t1, U_LSR(t0); andi t1, t1, 1; beqz t1, 7b; \
    lbu t1, U_RBR(t0)

#define PROBE(cause, code, ...) \
    li s1, 0; \
    __VA_ARGS__; \
    li t0, cause; \
    CHK_EQ(s1, t0, code); \
    CHK_EQ(s2, a0, (code + 1))

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    li s5, 0
    li t0, 200
1:  addi t0, t0, -1                # the window opens shortly after reset
    bnez t0, 1b

    li a0, ERR_PAGE
    li a1, 0x5A
    PROBE(5, 1, lw a2, 0(a0))
    PROBE(5, 3, lw a2, 0(a0))
    PROBE(7, 5, sw a1, 0(a0))
    PROBE(7, 7, sw a1, 0(a0))
    PROBE(7, 9, amoadd.w a2, a1, (a0))
    PROBE(5, 11, lr.w a2, (a0))
    li a0, ERR_PAGE + 0xFFC
    PROBE(5, 13, lw a2, 0(a0))
    li a0, ERR_PAGE + 0x100
    li s1, 0
    la s3, 2f
    jr a0
2:  li t0, 1
    CHK_EQ(s1, t0, 15)
    CHK_EQ(s2, a0, 16)
    li s3, 0
    li t0, 8
    CHK_EQ(s5, t0, 17)

    li a0, ERR_PAGE - 4
    sw a1, 0(a0)
    lw a2, 0(a0)
    CHK_EQ(a1, a2, 18)
    li a0, ERR_PAGE + 0x1000
    sw a1, 0(a0)
    lw a2, 0(a0)
    CHK_EQ(a1, a2, 19)
    li t0, 8
    CHK_EQ(s5, t0, 20)

    li a0, ERR_PAGE + 0x200
    SYNC('A')                      # window closed
    sw a1, 0(a0)                   # line filled and dirty
    SYNC('B')                      # SLVERR
    fence.i                        # write-back
    SYNC('C')                      # closed
    sw a1, 0x100(a0)
    SYNC('D')                      # DECERR
    fence.i
    SYNC('E')                      # closed
    sw a1, 0x180(a0)
    fence.i                        # a write-back that succeeds again
    li t0, 8
    CHK_EQ(s5, t0, 21)
    j test_pass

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

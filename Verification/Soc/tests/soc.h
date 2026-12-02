# B7 W6 SoC directed tests: shared header. Valid at both XLEN. No compressed instructions.
# Exit: a0 = 0 pass, a0 = n (1..65535) fail code n.
#   SoC bench     : sifive,test0 finisher at 0x100000: 0x5555 pass, (n << 16) | 0x3333 fail.
#   SPIKE_STANDALONE: HTIF tohost: 1 pass, (n << 1) | 1 fail (Spike has no finisher).
# Reserved by the helpers: s1 = last mcause/scause, s2 = last mtval, s5 = trap count.

#include "soc_test.h"
#if __riscv_xlen == 64
#define LREG ld
#define SREG sd
#define REGB 8
#else
#define LREG lw
#define SREG sw
#define REGB 4
#endif

#define FIN_BASE   FINISHER_BASE
#define MSIP       0x0000
#define MTIMECMP   0x4000
#define MTIME      0xBFF8

# UART registers (reg-shift 0)
#define U_RBR 0
#define U_THR 0
#define U_IER 1
#define U_IIR 2
#define U_FCR 2
#define U_LCR 3
#define U_MCR 4
#define U_LSR 5
#define U_MSR 6
#define U_SCR 7
#define U_DLL 0
#define U_DLM 1

#ifdef SPIKE_STANDALONE
#define UART_SRC 1
#else
#define UART_SRC 10
#endif

#define FAIL(n) li a0, n; j soc_done
#define CHK_EQ(a, b, n) beq a, b, 9f; FAIL(n); 9:
#define CHK_NE(a, b, n) bne a, b, 9f; FAIL(n); 9:
# rd = (1 << (XLEN-1)) | c : an interrupt mcause value
#define MK_INTR(rd, c) li rd, 1; slli rd, rd, __riscv_xlen - 1; ori rd, rd, c

# Common tail: pass/fail/exit. Place at the end of .text.
#ifdef SPIKE_STANDALONE
#define SOC_TAIL \
test_pass: li a0, 0; \
soc_done: \
    slli a0, a0, 1; \
    ori a0, a0, 1; \
    la t5, tohost; \
    sw a0, 0(t5); \
1:  j 1b; \
    .section .tohost, "aw", @progbits; \
    .globl tohost; \
    .balign 8; \
tohost: .8byte 0; \
    .globl fromhost; \
fromhost: .8byte 0
#else
#define SOC_TAIL \
test_pass: li a0, 0; \
soc_done: \
    li t5, FIN_BASE; \
    beqz a0, 2f; \
    slli a0, a0, 16; \
    li t6, 0x3333; \
    or a0, a0, t6; \
    j 3f; \
2:  li a0, 0x5555; \
3:  sw a0, 0(t5); \
1:  j 1b
#endif

# Skip-the-instruction M trap handler (non-fetch faults, ecall not expected): s1 = mcause, s2 = mtval, s5 += 1
#define M_TRAP_SKIP \
mtrap_skip: \
    csrr s1, mcause; \
    csrr s2, mtval; \
    addi s5, s5, 1; \
    csrr t6, mepc; \
    addi t6, t6, 4; \
    csrw mepc, t6; \
    mret

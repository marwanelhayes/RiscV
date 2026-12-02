/* =============================================================================
 * soc_test.h
 * -----------------------------------------------------------------------------
 * Constants and end-of-test macros for the SoC directed tests (soc_top, QEMU
 * virt map, card B7 W6). Values mirror Design/Common/shared_pkg.sv (SOC_*) and
 * the register maps of Design/Peripherals/*.sv. Contract: Verification/Soc/README.md.
 * ===========================================================================*/
#ifndef SOC_TEST_H
#define SOC_TEST_H

/* ── Map ──────────────────────────────────────────────────────────────────── */
#define DRAM_BASE        0x80000000      /* _start; 64 MiB */
#define DRAM_SIZE        0x04000000
#define ROM_BASE         0x00001000      /* reset vector, 4 KiB */

/* ── sifive,test0 finisher (32-bit write, low 16 bits select) ─────────────── */
#define FINISHER_BASE    0x00100000
#define FINISHER_PASS    0x5555
#define FINISHER_FAIL    0x3333          /* | (code << 16) */

/* ── CLINT (ACLINT MSWI + MTIMER, SiFive layout) ─────────────────────────── */
#define CLINT_BASE       0x02000000
#define CLINT_MSIP       (CLINT_BASE + 0x0000)
#define CLINT_MTIMECMP   (CLINT_BASE + 0x4000)   /* lo; hi at +4 */
#define CLINT_MTIME      (CLINT_BASE + 0xBFF8)   /* lo; hi at +4 */

/* ── PLIC (31 sources, 2 contexts: 0 = M, 1 = S) ──────────────────────────── */
#define PLIC_BASE        0x0C000000
#define PLIC_PRIORITY(id)   (PLIC_BASE + 4 * (id))
#define PLIC_PENDING        (PLIC_BASE + 0x001000)
#define PLIC_ENABLE(ctx)    (PLIC_BASE + 0x002000 + 0x80 * (ctx))
#define PLIC_THRESHOLD(ctx) (PLIC_BASE + 0x200000 + 0x1000 * (ctx))
#define PLIC_CLAIM(ctx)     (PLIC_BASE + 0x200004 + 0x1000 * (ctx))
#define UART_IRQ         10

/* ── ns16550a UART (reg-shift 0: byte registers, use lb/lbu/sb) ───────────── */
#define UART_BASE        0x10000000
#define UART_RBR         (UART_BASE + 0)   /* read, DLAB = 0 */
#define UART_THR         (UART_BASE + 0)   /* write, DLAB = 0 */
#define UART_IER         (UART_BASE + 1)
#define UART_IIR         (UART_BASE + 2)   /* read */
#define UART_FCR         (UART_BASE + 2)   /* write */
#define UART_LCR         (UART_BASE + 3)
#define UART_MCR         (UART_BASE + 4)
#define UART_LSR         (UART_BASE + 5)
#define UART_MSR         (UART_BASE + 6)
#define UART_SCR         (UART_BASE + 7)
#define UART_LSR_DR      0x01
#define UART_LSR_THRE    0x20

/* ── CSR numbers the assembler may not know ───────────────────────────────── */
#define CSR_STIMECMP     0x14D
#define CSR_STIMECMPH    0x15D
#define CSR_MENVCFG      0x30A
#define CSR_MENVCFGH     0x31A

/* ── End of test: one 32-bit store to the finisher (clobbers t5, t6) ─────── */
#define SOC_PASS                      \
    li t6, FINISHER_BASE;             \
    li t5, FINISHER_PASS;             \
    sw t5, 0(t6);                     \
1:  j 1b

#define SOC_FAIL(code)                \
    li t6, FINISHER_BASE;             \
    li t5, ((code) << 16) | FINISHER_FAIL; \
    sw t5, 0(t6);                     \
1:  j 1b

#endif

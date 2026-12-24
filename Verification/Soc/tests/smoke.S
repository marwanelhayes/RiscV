# Smoke test of the SoC flow (build_tests.py --soc, soc_top, finisher end): the boot ROM
# ran (a0 = mhartid = 0, a1 = 0, t0 = 0x8000_0000, zero-extended on RV64) and _start is the
# first instruction in DRAM; one DRAM store/load round trip; then the finisher pass write with
# a nonzero upper half, which the finisher ignores for a pass.
#include "soc_test.h"

    .section .text.init
    .globl _start
_start:
    bnez a0, fail
    bnez a1, fail
    li   t1, DRAM_BASE
    bne  t0, t1, fail
    la   t2, scratch
    li   t3, 0x5a
    sw   t3, 0(t2)
    lw   t4, 0(t2)
    bne  t3, t4, fail
    li   t6, FINISHER_BASE
    li   t5, 0xABCD0000 | FINISHER_PASS
    sw   t5, 0(t6)
1:  j 1b
fail:
    SOC_FAIL(1)

    .data
scratch:
    .word 0

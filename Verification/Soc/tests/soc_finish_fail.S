# soc_finish_fail. The finisher ignores a value it does not know and a store that is not a full word; then the program
# reports fail code 0x2A. The run passes only when the bench sees exactly that code. Further finisher writes then
# drive every code bit and the pass flag both ways; the last one repeats the fail code 0x2A.
#include "soc.h"

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    li t0, FIN_BASE
    li t1, 0x7777
    sw t1, 0(t0)
    li t1, 0x1234
    sw t1, 0(t0)
    li t1, 0x5555
    sh t1, 0(t0)
    sb t1, 0(t0)
    sw t1, 4(t0)
#if __riscv_xlen == 64
    li t2, 0x0000555500007777       # a doubleword store acts through its low word only
    sd t2, 0(t0)
#endif
#ifdef SPIKE_STANDALONE
    li a0, 0x2A
    j soc_done
#else
    li t1, 0x002A3333
    li t2, 0xFFFF3333
    li t3, 0x5555
#if __riscv_xlen == 64
    li t4, 0x00005555002A3333
    sd t4, 0(t0)
#else
    sw t1, 0(t0)
#endif
    sw t2, 0(t0)
    sw t3, 0(t0)
    sw t1, 0(t0)
2:  j 2b
#endif
    SOC_TAIL

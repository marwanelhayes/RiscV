# SoC test 5: sstc_sti on the real CLINT time base. STI delegated to S; S writes stimecmp = time + N and
# takes the supervisor timer interrupt (scause = interrupt|5); mip.STIP is read-only while STCE = 1;
# stimecmp is illegal (cause 2) from S with STCE = 0 and with mcounteren.TM = 0. Spike: validated
# (needs the sstc ISA extension).
#include "soc.h"
#define STCSR  0x14D
#define STHCSR 0x15D
#define MENVH  0x31A
#define STIP   0x20
#if __riscv_xlen == 64
#define STCE_ON  li t0, 1; slli t0, t0, 63; csrs menvcfg, t0
#define STCE_OFF li t0, 1; slli t0, t0, 63; csrc menvcfg, t0
#define CMP_MAX  li t0, -1; csrw STCSR, t0
#define CMP_ZERO csrw STCSR, zero
#else
#define STCE_ON  lui t0, 0x80000; csrs MENVH, t0
#define STCE_OFF lui t0, 0x80000; csrc MENVH, t0
#define CMP_MAX  li t0, -1; csrw STHCSR, t0; csrw STCSR, t0
#define CMP_ZERO csrw STHCSR, zero; csrw STCSR, zero
#endif
    .section .text.init, "ax", @progbits
    .globl _start
_start:
    la t0, mtrap
    csrw mtvec, t0
    la t0, strap
    csrw stvec, t0
    li s5, 0
    li s6, 0
    STCE_ON
    li t0, 2
    csrw mcounteren, t0            # TM = 1
    li t0, STIP
    csrw mideleg, t0
    csrw mie, t0
    CMP_MAX
    # mip.STIP is read-only while STCE = 1
    li t0, STIP
    csrs mip, t0
    csrr t1, mip
    andi t1, t1, STIP
    CHK_EQ(t1, zero, 1)
    # S: arm stimecmp = time + 300, enable SIE, wait for the interrupt
    jal ra, to_s
    csrsi sstatus, 2               # SIE
1:
#if __riscv_xlen == 32
    csrr t3, timeh                 # time hi-lo-hi (time advances every clock: compare the high words)
    csrr t2, time
    csrr t4, timeh
    bne t4, t3, 1b
    csrw STHCSR, t3
    addi t2, t2, 300               # carry out of lo is impossible this early
    csrw STCSR, t2
    csrw STHCSR, t3
#else
    csrr t2, time
    addi t2, t2, 300
    csrw STCSR, t2
#endif
2:  beqz s6, 2b
    csrci sstatus, 2
    MK_INTR(t0, 5)
    CHK_EQ(s1, t0, 2)              # scause recorded by strap
    csrr t1, sip
    andi t1, t1, STIP
    CHK_EQ(t1, zero, 3)            # strap moved stimecmp away: STIP fell
    ecall
    # STCE = 0: S access illegal
    STCE_OFF
    jal ra, to_s
    li s5, 0
    csrr t0, STCSR
    ecall
    li t0, 1
    CHK_EQ(s5, t0, 5)
    li t0, 2
    CHK_EQ(s1, t0, 6)              # illegal instruction
    # STCE = 1, TM = 0: S access illegal
    STCE_ON
    csrw mcounteren, zero
    li s5, 0
    jal ra, to_s
    csrw STCSR, zero
    ecall
    li t0, 1
    CHK_EQ(s5, t0, 7)
    li t0, 2
    CHK_EQ(s1, t0, 8)
    j test_pass

to_s:
    li t0, 0x1880                  # MPP | MPIE
    csrc mstatus, t0
    li t0, 0x800
    csrs mstatus, t0
    csrw mepc, ra
    mret

# M trap: ecall from S (9) returns to M at the ecall's successor; anything else counts and skips
mtrap:
    csrr t6, mcause
    csrr t5, mepc
    addi t5, t5, 4
    csrw mepc, t5
    li t5, 9
    bne t6, t5, 1f
    li t6, 0x1800
    csrs mstatus, t6               # ecall from S: back to M
    mret
1:  mv s1, t6
    addi s5, s5, 1
    mret

strap:
    csrr s1, scause
    li s6, 1
    CMP_MAX
    sret
    SOC_TAIL

#   ======================= A RISCV RANDOM TEST CASES GENERATOR ======================    #
#   Generates a random RISC-V program in the standard encoding (RV32 or RV64: I, M, A,   #
#   the implemented F and D subsets, Zicsr, M/S/U-mode traps). The full-core testbench runs it    #
#   against the ISA golden model (Verification/Reference/riscv_iss_pkg.sv), so the program    #
#   needs no expected values of its own.                                                 #
#                           Authored by Amr Mohamed                                       #
#
# Program layout
#   0x000    : JAL x0, start
#   0x004    : trap handler - skips the trapping instruction (2 or 4 bytes, by its low bits) for exceptions (a fetch
#              access fault resumes at x25, the link of the JALR that left RAM; a fetch
#              instruction/page fault 1/12 likewise), returns to the interrupted
#              one for interrupts (clearing the software mip bits), then MRET; an
#              ECALL from U or S (mcause 8/9)
#              clears medeleg and returns to M, every other trap to the mode
#              it came from
#   stab     : S handler (stvec target; vectored slots all jump to it) - sepc += 2 or 4 (by the
#              parcel's low bits) for exceptions (sepc <- x25 for causes 1/12, checked first), SPP <- S for ECALL from U, SIE bit
#              cleared for interrupts, SRET
#   start    : prologue - mtvec <- 0x004, stvec <- stab, data base pointer, random GPR/FPR
#              values, FS = Initial, frm, Sv32 (RV32) / Sv39/48/57 (RV64, by seed) page tables + satp (VM_ROOT),
#              optional interrupt enables
#   body     : random instructions (32-bit, and the 16-bit RVC form in ~40 % of the eligible slots)
#              and small templates (forward branches/jumps,
#              JALR, counted loops, loads/stores around the data base pointer,
#              atomics (AMO*, LR/SC pairs, lone SCs) through the AMO address register,
#              ECALL/EBREAK, illegal encodings and misaligned accesses (supported in main memory;
#              RV32 FLD/FSD with address bits 1:0 != 0 raise address-misaligned, Unpriv §2.6),
#              F and D computational, FMA, convert, move, compare and classify instructions (single and double
#              mixed, so S operands are sometimes not NaN-boxed, Unpriv §21.2),
#              fetches and load/store/AMO/LR/SC outside RAM (access faults 1/5/7),
#              mstatus MPP/MPRV/TW writes, WFI after enabling a wake source (MIE 0 or 1),
#              U-mode windows: MRET to U, user code (counter reads under a
#              random mcounteren, M-CSR accesses, MRET/SRET/WFI), ECALL back;
#              S-mode windows: random medeleg/mideleg/stvec mode/mie/mip, MPP = S,
#              MRET to S, S code (S CSRs, counter reads, SRET, WFI, traps), ECALL back;
#              FS = Off windows: FP instructions and fcsr accesses that must trap;
#              S/U windows rewrite the identity superpage's U for their mode and access the
#              test pages through x25 (page faults 12/13/15, access faults 1/5/7))
#   end      : JAL x0, 0 (self-loop; the testbench stops when it commits)
#
# Outputs (in Program/Dump/ unless --out-dir is given):
#   binary1.txt       the image, one 32-bit word per line ($readmemb format; instructions may be 16 bits)
#   hex1.v            little-endian bytes ($readmemh format)
#   assembly1.s       address / hex / assembly listing
#   program_info.txt  number of 32-bit words in the image
#
# Usage: python3 riscv_testcase_generator.py [--xlen 32|64] [--count N] [--seed S]
#                                            [--no-interrupts] [--no-fp] [--out-dir DIR]

import argparse
import os
import random

# Registers reserved for the templates and the trap handler
BASE_REG = 27      # data base pointer (never overwritten by random code)
LOOP_REG = 26      # loop counter
JALR_REG = 25      # JALR target scratch
AMO_REG = 24       # atomic address (atomics have no offset)
HANDLER_REGS = (28, 29, 30)
S_HANDLER_REGS = (22, 23)     # the S handler can be preempted by the M handler, so it has its own
RESERVED = {0, BASE_REG, LOOP_REG, JALR_REG, AMO_REG, *HANDLER_REGS, *S_HANDLER_REGS}
FREE_GPRS = [r for r in range(1, 32) if r not in RESERVED]

MEM_BYTES = 131072
HANDLER_ADDR = 0x4

# CSR groups (addresses)
S_CSRS = [0x100, 0x104, 0x106, 0x10A, 0x140, 0x141, 0x142, 0x143, 0x144, 0x180]
PMP_CSRS = [0x3A0, 0x3A2, *range(0x3B0, 0x3C0), 0x3C0, 0x3EF]
RW_CSRS = [0x340, 0x343, 0x342, 0x341, 0x300, 0x304, 0x001, 0xB00, 0xB02,
           0x301, 0x344, 0x302, 0x303, 0xB03, 0xB1F, 0x323, 0x33F, 0x306, 0x30A,
           0x105] + S_CSRS + PMP_CSRS
RW_CSRS_RV32 = [0xB80, 0xB82, 0x310, 0xB83, 0x31A, 0x312, 0x3A1, 0x3A3]
READ_ONLY_FORM = [0x105, 0x302, 0x303, 0x3A1, 0x3A3] + PMP_CSRS    # only the privilege windows write these
READ_ONLY_CSRS = [0xC00, 0xC01, 0xC02, 0xF11, 0xF12, 0xF13, 0xF14]
READ_ONLY_CSRS_RV32 = [0xC80, 0xC81, 0xC82]
UNKNOWN_CSRS = [0x7C0, 0x5C0, 0x5A8, 0x747, 0x7B0, 0x320, 0xB20]
M_CSRS = [c for c in RW_CSRS + READ_ONLY_CSRS if (c >> 8) & 3 == 3]     # illegal in U
M_CSRS_RV32 = [c for c in RW_CSRS_RV32 if (c >> 8) & 3 == 3]
MSTATUS_MPP = 0x1800
MSTATUS_FS = 0x6000
TSR = 0x400000
MEDELEG_MASK = 0x000803FF & ~(1 << 9)    # S ECALL is never delegated: the window always ends in M
MSTATUS_MPRV = 1 << 17

# RV32 Sv32 layout (RAM 128 KiB): root table, one L0 table, one physical test page
VM_ROOT, VM_L0, VM_PAGE = 0xC000, 0xD000, 0xE000
VM_LEAF = 0xCF                 # D A X W R V (identity megapage root[0]; U added for U windows)
VM_TEST_VA = 0x00400000        # root[1] -> L0: 8 test pages at VM_TEST_VA + 4K*n, all on VM_PAGE
VM_FAULT_VAS = [0x00800000, 0x00C00000, 0x01000000, 0x01400000]
# root[2] misaligned megapage, root[3] pointer with A set, root[4] pointer beyond RAM, root[5] V = 0
# RV64: the same table (8-byte PTEs) is the level-1 table (2 MiB entries) at VM_ROOT; VPN[1] = 0 is reached
# through 1 / 2 / 3 pointer tables (Sv39 / Sv48 / Sv57) from the satp root, the last of VM_UP_TABLES
VM_UP_TABLES = [0x10000, 0x11000, 0x12000]
VM_TEST_VA64 = 0x00200000
VM_FAULT_VAS64 = [0x00400000, 0x00600000, 0x00800000, 0x00A00000]


def bits(value, width):
    return format(value & ((1 << width) - 1), '0{}b'.format(width))


SFENCE_VMA = bits(0x12000073, 32)   # SFENCE.VMA x0, x0


class Program:
    def __init__(self):
        self.words = []          # [binary string (16 or 32 bits; a zero fill is longer), assembly]
        self.fixups = []         # (index, address, build(offset) -> (bin, asm), label, width)
        self.labels = {}         # byte addresses
        self.size = 0            # bytes emitted so far

    def emit(self, binary, asm):
        assert len(binary) in (16, 32) and set(binary) <= {'0', '1'}, (binary, asm)
        self.words.append([binary, asm])
        self.size += len(binary) // 8

    def fill(self, nbytes, asm):
        self.words.append(['0' * (8 * nbytes), asm])
        self.size += nbytes

    def emit_fixup(self, label, build, width=32):
        self.fixups.append((len(self.words), self.size, build, label, width))
        self.words.append(None)
        self.size += width // 8

    def label(self, name):
        self.labels[name] = self.size

    def resolve(self):
        for index, address, build, label, width in self.fixups:
            item = list(build(self.labels[label] - address))
            assert len(item[0]) == width, item
            self.words[index] = item


# ── Encoders ──────────────────────────────────────────────────────────────────
def r_type(f7, rs2, rs1, f3, rd, op):
    return bits(f7, 7) + bits(rs2, 5) + bits(rs1, 5) + bits(f3, 3) + bits(rd, 5) + bits(op, 7)


def i_type(imm, rs1, f3, rd, op):
    return bits(imm, 12) + bits(rs1, 5) + bits(f3, 3) + bits(rd, 5) + bits(op, 7)


def s_type(imm, rs2, rs1, f3, op):
    v = imm & 0xFFF
    return bits(v >> 5, 7) + bits(rs2, 5) + bits(rs1, 5) + bits(f3, 3) + bits(v, 5) + bits(op, 7)


def b_type(imm, rs2, rs1, f3):
    v = imm & 0x1FFF
    return (bits(v >> 12, 1) + bits(v >> 5, 6) + bits(rs2, 5) + bits(rs1, 5) + bits(f3, 3) +
            bits(v >> 1, 4) + bits(v >> 11, 1) + '1100011')


def u_type(imm20, rd, op):
    return bits(imm20, 20) + bits(rd, 5) + bits(op, 7)


def amo_type(f5, rs2, rs1, f3, rd, aq=0, rl=0):
    return r_type((f5 << 2) | (aq << 1) | rl, rs2, rs1, f3, rd, AMO_OP)


def j_type(imm, rd):
    v = imm & 0x1FFFFF
    return (bits(v >> 20, 1) + bits(v >> 1, 10) + bits(v >> 11, 1) + bits(v >> 12, 8) +
            bits(rd, 5) + '1101111')


OP_IMM, OP, OP_IMM_32, OP_32 = 0b0010011, 0b0110011, 0b0011011, 0b0111011
LOAD, STORE, JALR_OP = 0b0000011, 0b0100011, 0b1100111
LUI_OP, AUIPC_OP, SYSTEM, MISC_MEM, OP_FP = 0b0110111, 0b0010111, 0b1110011, 0b0001111, 0b1010011
AMO_OP = 0b0101111

R_OPS = {'ADD': (0, 0), 'SUB': (0x20, 0), 'SLL': (0, 1), 'SLT': (0, 2), 'SLTU': (0, 3), 'XOR': (0, 4),
         'SRL': (0, 5), 'SRA': (0x20, 5), 'OR': (0, 6), 'AND': (0, 7),
         'MUL': (1, 0), 'MULH': (1, 1), 'MULHSU': (1, 2), 'MULHU': (1, 3),
         'DIV': (1, 4), 'DIVU': (1, 5), 'REM': (1, 6), 'REMU': (1, 7)}
W_OPS = {'ADDW': (0, 0), 'SUBW': (0x20, 0), 'SLLW': (0, 1), 'SRLW': (0, 5), 'SRAW': (0x20, 5),
         'MULW': (1, 0), 'DIVW': (1, 4), 'DIVUW': (1, 5), 'REMW': (1, 6), 'REMUW': (1, 7)}
I_OPS = {'ADDI': 0, 'SLTI': 2, 'SLTIU': 3, 'XORI': 4, 'ORI': 6, 'ANDI': 7}
BRANCHES = {'BEQ': 0, 'BNE': 1, 'BLT': 4, 'BGE': 5, 'BLTU': 6, 'BGEU': 7}
LOADS = {'LB': (0, 1), 'LH': (1, 2), 'LW': (2, 4), 'LBU': (4, 1), 'LHU': (5, 2)}
STORES = {'SB': (0, 1), 'SH': (1, 2), 'SW': (2, 4)}
LOADS64 = {'LD': (3, 8), 'LWU': (6, 4)}
STORES64 = {'SD': (3, 8)}
CSR_OPS = {'CSRRW': 1, 'CSRRS': 2, 'CSRRC': 3, 'CSRRWI': 5, 'CSRRSI': 6, 'CSRRCI': 7}
FP_ARITH = {'FADD.S': 0b0000000, 'FSUB.S': 0b0000100, 'FMUL.S': 0b0001000, 'FDIV.S': 0b0001100}
FP_SGNJ = {'FSGNJ.S': 0, 'FSGNJN.S': 1, 'FSGNJX.S': 2}
FP_MINMAX = {'FMIN.S': 0, 'FMAX.S': 1}
FP_CMP = {'FEQ.S': 2, 'FLT.S': 1, 'FLE.S': 0}
FP_FMA = {'FMADD': 0b1000011, 'FMSUB': 0b1000111, 'FNMSUB': 0b1001011, 'FNMADD': 0b1001111}
D_PROB = 0.5                       # share of FP instructions emitted in double precision (fmt D)
FLD_PROB = 0.5                     # share of FP loads/stores emitted as FLD/FSD
ROUND_MODES = [0, 1, 2, 3, 4, 7]   # 7 = DYN (frm only ever holds 0..4)
AMO_OPS = {'AMOADD': 0b00000, 'AMOSWAP': 0b00001, 'AMOXOR': 0b00100, 'AMOOR': 0b01000, 'AMOAND': 0b01100,
           'AMOMIN': 0b10000, 'AMOMAX': 0b10100, 'AMOMINU': 0b11000, 'AMOMAXU': 0b11100}
LR_F5, SC_F5 = 0b00010, 0b00011
LOAD_FP, STORE_FP = 0b0000111, 0b0100111

# ── RVC encoders (Unpriv §27.5-27.8) ──────────────────────────────────────────
C_PROB = 0.4                     # share of eligible slots emitted as the 16-bit form
CREGS = list(range(8, 16))       # x8-x15 / f8-f15, the registers the 3-bit fields reach
C_NOP = '0000000000000001'
C_EBREAK = '1001000000000010'
CA_OPS = {'SUB': (0, 0), 'XOR': (0, 1), 'OR': (0, 2), 'AND': (0, 3), 'SUBW': (1, 0), 'ADDW': (1, 1)}


def sc(value, order):
    """Instruction bits from the immediate bits listed in `order` (MSB first)."""
    return ''.join(str((value >> b) & 1) for b in order)


def is_c(r):
    return 8 <= r <= 15


def c_ci(f3, imm, rd, op='01'):
    return f3 + sc(imm, [5]) + bits(rd, 5) + bits(imm, 5) + op


def c_j(f3, imm):
    assert -2048 <= imm < 2048 and imm % 2 == 0, imm
    return f3 + sc(imm, [11, 4, 9, 8, 10, 6, 7, 3, 2, 1, 5]) + '01'


def c_b(f3, rs1, imm):
    assert -256 <= imm < 256 and imm % 2 == 0, imm
    return f3 + sc(imm, [8, 4, 3]) + bits(rs1 - 8, 3) + sc(imm, [7, 6, 2, 1, 5]) + '01'


def c_mem(store, size, fp, sp, rb, r, imm):
    """C.LW/LD/FLW/FLD and C.SW/SD/FSW/FSD (base rb in x8-x15, r in x8-x15) or the SP forms (base x2)."""
    f3 = ('11' if store else '01') + ('1' if (size == 8 or fp) else '0')
    if fp and size == 8:
        f3 = '101' if store else '001'                      # C.FSD / C.FLD (Zcd)
    if sp:
        if store:
            return f3 + sc(imm, [5, 4, 3, 2, 7, 6] if size == 4 else [5, 4, 3, 8, 7, 6]) + bits(r, 5) + '10'
        return f3 + sc(imm, [5]) + bits(r, 5) + sc(imm, [4, 3, 2, 7, 6] if size == 4 else [4, 3, 8, 7, 6]) + '10'
    return f3 + sc(imm, [5, 4, 3]) + bits(rb - 8, 3) + sc(imm, [2, 6] if size == 4 else [7, 6]) + bits(r - 8, 3) + '00'


def c_rr(name, rd, rs1, rs2):
    """16-bit form of ADD/SUB/XOR/OR/AND/ADDW/SUBW rd, rs1, rs2 (rd != 0), or None."""
    if name == 'ADD':
        if rs1 == 0 and rs2 != 0:
            return '1000' + bits(rd, 5) + bits(rs2, 5) + '10'      # C.MV
        if rs2 == 0 and rs1 != 0:
            return '1000' + bits(rd, 5) + bits(rs1, 5) + '10'      # C.MV
        if rs1 == rd and rs2 != 0:
            return '1001' + bits(rd, 5) + bits(rs2, 5) + '10'      # C.ADD
        if rs2 == rd and rs1 != 0:
            return '1001' + bits(rd, 5) + bits(rs1, 5) + '10'      # C.ADD
        return None
    if name in CA_OPS:
        w, f = CA_OPS[name]
        if rd != rs1 and name not in ('SUB', 'SUBW'):
            rs1, rs2 = rs2, rs1
        if rd == rs1 and is_c(rd) and is_c(rs2):
            return '100' + str(w) + '11' + bits(rd - 8, 3) + bits(f, 2) + bits(rs2 - 8, 3) + '01'
    return None


def c_addi(rd, rs1, imm):
    """16-bit form of ADDI: C.ADDI, C.LI, C.ADDI16SP, C.ADDI4SPN, or None."""
    if rd == rs1 and rd != 0 and imm != 0 and -32 <= imm < 32:
        return c_ci('000', imm, rd)
    if rs1 == 0 and rd != 0 and -32 <= imm < 32:
        return c_ci('010', imm, rd)
    if rd == rs1 == 2 and imm != 0 and imm % 16 == 0 and -512 <= imm < 512:
        return '011' + sc(imm, [9]) + '00010' + sc(imm, [4, 6, 8, 7, 5]) + '01'
    if rs1 == 2 and is_c(rd) and 0 < imm < 1024 and imm % 4 == 0:
        return '000' + sc(imm, [5, 4, 9, 8, 7, 6, 2, 3]) + bits(rd - 8, 3) + '00'
    return None


def c_lui(rd, imm20):
    nz = imm20 & 63
    if nz & 32:
        nz -= 64
    if rd in (0, 2) or nz == 0 or (nz & 0xFFFFF) != imm20:
        return None
    return c_ci('011', nz, rd)


def c_shift(name, rd, rs1, shamt):
    """C.SLLI / C.SRLI / C.SRAI (shamt != 0, rd = rs1), or None."""
    if rd != rs1 or shamt == 0:
        return None
    if name == 'SLLI':
        return '000' + sc(shamt, [5]) + bits(rd, 5) + bits(shamt, 5) + '10' if rd != 0 else None
    if not is_c(rd):
        return None
    return '100' + sc(shamt, [5]) + ('00' if name == 'SRLI' else '01') + bits(rd - 8, 3) + bits(shamt, 5) + '01'


def c_andi(rd, rs1, imm):
    if rd == rs1 and is_c(rd) and -32 <= imm < 32:
        return '100' + sc(imm, [5]) + '10' + bits(rd - 8, 3) + bits(imm, 5) + '01'
    return None




class Generator:
    def __init__(self, xlen, count, interrupts, fp=True):
        self.p = Program()
        self.xlen = xlen
        self.vm_mode = 0     # RV64 satp.MODE offset: 0 Sv39, 1 Sv48, 2 Sv57
        self.vm_test_va, self.vm_fault_vas = (VM_TEST_VA, VM_FAULT_VAS) if xlen == 32 else (VM_TEST_VA64, VM_FAULT_VAS64)
        self.count = count
        self.interrupts = interrupts
        self.fp = fp
        self.in_loop = False
        self.stored = []         # (offset, size) of earlier stores, reused by loads
        self.no_c = False        # force the 32-bit form
        self.pages = 0           # 4 KiB page straddles forced so far

    # ── helpers ───────────────────────────────────────────────────────────────
    def reg(self):
        if random.random() < 0.3:      # x8-x15: the registers the 16-bit forms reach
            return random.choice(CREGS)
        return random.choice(FREE_GPRS)

    def src(self):
        # Mostly registers in use, sometimes x0 or the base pointer (read only)
        if random.random() < 0.2:
            return random.choice(CREGS)
        return random.choice(FREE_GPRS + [0, BASE_REG])

    def tie(self, rd, rs):
        # rs1 = rd about 30 % of the time (the 16-bit forms overwrite their first source)
        return rd if random.random() < 0.4 else rs

    def imm12(self):
        if random.random() < 0.3:
            return random.randint(-32, 31)
        return random.randint(-2048, 2047)

    def emit_c(self, binary, asm, c=None):
        """Emit `binary`, or its 16-bit form `c` (None: not eligible) in C_PROB of the cases."""
        if c is not None and not self.no_c and random.random() < C_PROB:
            self.p.emit(c, asm + '  (RVC)')
        else:
            self.p.emit(binary, asm)

    def c_pad(self):
        if random.random() < 0.5:
            self.p.emit(C_NOP, 'C.NOP')
        else:
            rd, imm = self.reg(), random.choice([i for i in range(-32, 32) if i])
            self.p.emit(c_ci('000', imm, rd), 'C.ADDI x{}, {}'.format(rd, imm))

    def straddle(self):
        """Pad with C.NOP / C.ADDI so one 32-bit instruction starts 2 bytes before a 4-byte word, 64-byte cache line or
        4 KiB page boundary (Unpriv §27.1: it crosses it). A far page boundary is reached by jumping over a zero fill.
        Returns the instructions emitted."""
        p = self.p
        start = len(p.words)
        roll = random.random()
        if roll < 0.05 and self.pages < 2:
            dist = (4094 - p.size) % 4096
            if dist >= 8:
                p.emit(j_type(dist, 0), 'JAL x0, {:+d}  (over a zero fill, to 2 bytes before a 4 KiB page)'.format(dist))
                p.fill(dist - 4, 'zero fill ({} bytes, skipped)'.format(dist - 4))
            else:
                for _ in range(dist // 2):
                    self.c_pad()
            self.pages += 1
        elif roll < 0.22:
            dist = (62 - p.size) % 64
            if dist > 24:
                return 0
            for _ in range(dist // 2):
                self.c_pad()
        elif roll < 0.26:
            for _ in range((2 - p.size) % 4 // 2):
                self.c_pad()
        else:
            return 0
        self.no_c = True
        self.emit_alu()          # the straddling 32-bit instruction
        self.no_c = False
        return len(p.words) - start

    def li(self, rd, value):
        """Load a sign-extended 32-bit constant with LUI + ADDI."""
        value &= 0xFFFFFFFF
        lo = value & 0xFFF
        if lo & 0x800:
            lo -= 0x1000
        hi = ((value - lo) >> 12) & 0xFFFFF
        self.p.emit(u_type(hi, rd, LUI_OP), 'LUI x{}, 0x{:x}'.format(rd, hi))
        self.p.emit(i_type(lo, rd, 0, rd, OP_IMM), 'ADDI x{}, x{}, {}'.format(rd, rd, lo))

    def interesting(self):
        return random.choice([0, 1, -1, 0x7FFFFFFF, -0x80000000, 0xFFFF, 0x8000, 0x7F, 0x80,
                              random.getrandbits(32), random.getrandbits(32), random.randint(-64, 64),
                              # IEEE single corner patterns (FMV.W.X puts them in FP registers)
                              0x7FC00000, 0x7FA00001, 0xFF800000, 0x7F800000, 0x80000000,
                              0x00000001, 0x807FFFFF, 0x3F800000, 0xBF800000, 0x4B000000])

    # ── instruction emitters ─────────────────────────────────────────────────
    def emit_alu(self):
        kind = random.random()
        if kind < 0.02:
            f7 = random.choice([0b0000010, 0b0000100, 0b0100001, 0b1000000, 0b0010000])
            rd, rs1, rs2 = self.reg(), self.src(), self.src()
            self.p.emit(r_type(f7, rs2, rs1, random.randint(0, 7), rd, OP),
                        'ILLEGAL (R-type funct7 {:07b})'.format(f7))
        elif kind < 0.35:
            name = random.choice(list(R_OPS))
            f7, f3 = R_OPS[name]
            rd, rs1, rs2 = self.reg(), self.src(), self.src()
            rs1 = self.tie(rd, rs1)
            if name == 'ADD' and random.random() < 0.15:
                rs1 = 0
            self.emit_c(r_type(f7, rs2, rs1, f3, rd, OP), '{} x{}, x{}, x{}'.format(name, rd, rs1, rs2),
                        c_rr(name, rd, rs1, rs2))
        elif kind < 0.60:
            name = random.choice(list(I_OPS))
            rd, rs1, imm = self.reg(), self.src(), self.imm12()
            rs1 = self.tie(rd, rs1)
            if name == 'ADDI':
                special = random.random()
                if special < 0.04:                         # ADDI16SP: sp = sp + 16 * n
                    rd = rs1 = 2
                    imm = 16 * random.randint(-32, 31)
                elif special < 0.08:                       # ADDI4SPN: rd = sp + 4 * n
                    rd, rs1, imm = random.choice(CREGS), 2, 4 * random.randint(1, 255)
                elif special < 0.13:                       # LI
                    rs1 = 0
            c = c_addi(rd, rs1, imm) if name == 'ADDI' else c_andi(rd, rs1, imm) if name == 'ANDI' else None
            self.emit_c(i_type(imm, rs1, I_OPS[name], rd, OP_IMM), '{} x{}, x{}, {}'.format(name, rd, rs1, imm), c)
        elif kind < 0.75:
            name = random.choice(['SLLI', 'SRLI', 'SRAI'])
            rd, rs1 = self.reg(), self.src()
            rs1 = self.tie(rd, rs1)
            shamt = random.randint(0, self.xlen - 1)
            hi = 0x400 if name == 'SRAI' else 0
            f3 = 1 if name == 'SLLI' else 5
            self.emit_c(i_type(hi | shamt, rs1, f3, rd, OP_IMM), '{} x{}, x{}, {}'.format(name, rd, rs1, shamt),
                        c_shift(name, rd, rs1, shamt))
        elif kind < 0.85 or self.xlen == 32:
            name = random.choice(['LUI', 'AUIPC'])
            rd, imm = self.reg(), random.getrandbits(20)
            if name == 'LUI' and random.random() < 0.25:
                imm = random.choice([random.randint(1, 31), 0xFFFFF - random.randint(0, 31)])
            op = LUI_OP if name == 'LUI' else AUIPC_OP
            self.emit_c(u_type(imm, rd, op), '{} x{}, 0x{:x}'.format(name, rd, imm),
                        c_lui(rd, imm) if name == 'LUI' else None)
        elif random.random() < 0.5:
            name = random.choice(list(W_OPS))
            f7, f3 = W_OPS[name]
            rd, rs1, rs2 = self.reg(), self.src(), self.src()
            rs1 = self.tie(rd, rs1)
            self.emit_c(r_type(f7, rs2, rs1, f3, rd, OP_32), '{} x{}, x{}, x{}'.format(name, rd, rs1, rs2),
                        c_rr(name, rd, rs1, rs2))
        else:
            name = random.choice(['ADDIW', 'SLLIW', 'SRLIW', 'SRAIW'])
            rd, rs1 = self.reg(), self.src()
            rs1 = self.tie(rd, rs1)
            if name == 'ADDIW':
                imm = self.imm12()
                c = c_ci('001', imm, rd) if rd == rs1 and rd != 0 and -32 <= imm < 32 else None
                self.emit_c(i_type(imm, rs1, 0, rd, OP_IMM_32), 'ADDIW x{}, x{}, {}'.format(rd, rs1, imm), c)
            else:
                shamt = random.randint(0, 31)
                hi = 0x400 if name == 'SRAIW' else 0
                f3 = 1 if name == 'SLLIW' else 5
                self.p.emit(i_type(hi | shamt, rs1, f3, rd, OP_IMM_32),
                            '{} x{}, x{}, {}'.format(name, rd, rs1, shamt))

    def emit_mem(self, allow_traps=True):
        loads = dict(LOADS, **(LOADS64 if self.xlen == 64 else {}))
        stores = dict(STORES, **(STORES64 if self.xlen == 64 else {}))
        is_store = random.random() < 0.5
        fp = self.fp and random.random() < 0.08          # FLW / FSW / FLD / FSD
        if fp:
            if random.random() < FLD_PROB:
                name, f3, size = ('FSD' if is_store else 'FLD'), 3, 8
            else:
                name, f3, size = ('FSW' if is_store else 'FLW'), 2, 4
        else:
            name = random.choice(list(stores if is_store else loads))
            f3, size = (stores if is_store else loads)[name]
        offset = random.randrange(-self.data_bytes, 0, size)
        if not is_store and self.stored and random.random() < 0.7:
            # Read back (part of) an earlier store so sub-word extraction is visible
            base, ssize = random.choice(self.stored)
            if size <= ssize:
                offset = base + size * random.randrange(ssize // size)
            else:
                offset = base - (base % size)
        if is_store:
            self.stored.append((offset, size))
        if allow_traps and size > 1 and random.random() < 0.05:
            offset += random.randint(1, size - 1)          # misaligned: supported in main memory (Unpriv §2.6);
                                                           # RV32 FLD/FSD off a 4-byte multiple: address-misaligned
        pre = 'f' if fp else 'x'
        if name in ('LW', 'SW', 'LD', 'SD', 'FLW', 'FSW', 'FLD', 'FSD') and (not fp or self.xlen == 32 or size == 8) \
                and not self.no_c and random.random() < C_PROB:
            # 16-bit form: the compressed loads/stores take x8-x15 or x2 as base, so a pointer is set up first
            sp = random.getrandbits(1)
            limit = (504 if size == 8 else 252) if sp else (248 if size == 8 else 124)
            imm = random.randrange(0, min(limit, offset + 2048) + 1, size)
            rb = 2 if sp else random.choice(CREGS)
            if fp:
                r = random.randint(0, 31) if sp else random.choice(CREGS)
            elif is_store:
                r = self.src() if sp else random.choice(CREGS)
            else:
                r = random.choice(FREE_GPRS) if sp else random.choice(CREGS)
            self.p.emit(i_type(offset - imm, BASE_REG, 0, rb, OP_IMM), 'ADDI x{}, x{}, {}'.format(rb, BASE_REG, offset - imm))
            self.p.emit(c_mem(is_store, size, fp, sp, rb, r, imm), '{} {}{}, {}(x{})  (RVC)'.format(name, pre, r, imm, rb))
        elif is_store:
            rs2 = random.randint(0, 31) if fp else self.src()
            self.p.emit(s_type(offset, rs2, BASE_REG, f3, STORE_FP if fp else STORE),
                        '{} {}{}, {}(x{})'.format(name, pre, rs2, offset, BASE_REG))
        else:
            rd = random.randint(0, 31) if fp else self.reg()
            self.p.emit(i_type(offset, BASE_REG, f3, rd, LOAD_FP if fp else LOAD),
                        '{} {}{}, {}(x{})'.format(name, pre, rd, offset, BASE_REG))

    def emit_atomic(self, budget, allow_traps=True):
        """ADDI x24 = base + offset, then an AMO*, an LR ... SC pair or a lone SC."""
        if budget < 4:
            return 0
        size = 8 if (self.xlen == 64 and random.random() < 0.4) else 4
        f3, sfx = (3, '.D') if size == 8 else (2, '.W')
        offset = random.randrange(-self.data_bytes, 0, size)
        if self.stored and random.random() < 0.5:
            base, _ = random.choice(self.stored)
            offset = base - (base % size)              # hit data written earlier
        misaligned = allow_traps and random.random() < 0.05
        if misaligned:
            offset += random.randint(1, size - 1)      # misaligned atomic: access fault 5/7 (Unpriv §13.2, §13.4)
        else:
            self.stored.append((offset, size))
        p = self.p
        p.emit(i_type(offset, BASE_REG, 0, AMO_REG, OP_IMM), 'ADDI x{}, x{}, {}'.format(AMO_REG, BASE_REG, offset))
        n = 1
        aq, rl = random.getrandbits(1), random.getrandbits(1)
        roll = random.random()
        if roll < 0.6:
            name = random.choice(list(AMO_OPS))
            rd, rs2 = self.reg(), self.src()
            p.emit(amo_type(AMO_OPS[name], rs2, AMO_REG, f3, rd, aq, rl),
                   '{}{} x{}, x{}, (x{})'.format(name, sfx, rd, rs2, AMO_REG))
            return n + 1
        if roll < 0.9:
            rd = self.reg()
            p.emit(amo_type(LR_F5, 0, AMO_REG, f3, rd, aq, rl), 'LR{} x{}, (x{})'.format(sfx, rd, AMO_REG))
            n += 1
            for _ in range(random.randint(0, 2)):      # constrained LR/SC loop body
                self.emit_alu()
                n += 1
            if random.random() < 0.2:                  # SC to another address: fails
                p.emit(i_type(size, AMO_REG, 0, AMO_REG, OP_IMM), 'ADDI x{}, x{}, {}'.format(AMO_REG, AMO_REG, size))
                n += 1
        rd, rs2 = self.reg(), self.src()
        p.emit(amo_type(SC_F5, rs2, AMO_REG, f3, rd, aq, rl), 'SC{} x{}, x{}, (x{})'.format(sfx, rd, rs2, AMO_REG))
        return n + 1

    def emit_csr(self):
        rd = self.reg()
        name = random.choice(list(CSR_OPS))
        f3 = CSR_OPS[name]
        roll = random.random()
        if roll < 0.60:
            csr = random.choice(RW_CSRS + (RW_CSRS_RV32 if self.xlen == 32 else []))
        elif roll < 0.80:
            csr = random.choice(READ_ONLY_CSRS + (READ_ONLY_CSRS_RV32 if self.xlen == 32 else []))
        elif roll < 0.90:
            # frm/fcsr: only forms that keep frm a valid rounding mode (0..4)
            csr = random.choice([0x002, 0x003])
            name, f3 = random.choice([('CSRRWI', 5), ('CSRRS', 2), ('CSRRCI', 7)] +
                                     ([('CSRRSI', 6)] if csr == 0x003 else []))
            uimm = random.randint(0, 4) if (csr == 0x002 and f3 == 5) else random.randint(0, 31)
            rs1 = 0 if f3 == 2 else uimm
            self.p.emit(i_type(csr, rs1, f3, rd, SYSTEM), '{} x{}, 0x{:x}, {}'.format(name, rd, csr, rs1))
            return
        else:
            csr = random.choice(UNKNOWN_CSRS + (READ_ONLY_CSRS_RV32 + RW_CSRS_RV32 if self.xlen == 64 else [0x757]))
        rs1 = random.randint(0, 31) if f3 >= 5 else random.choice([0, self.src()])
        if csr in READ_ONLY_FORM or csr == 0x180:    # satp: only the prologue writes it
            name, f3, rs1 = 'CSRRS', 2, 0
        self.p.emit(i_type(csr, rs1, f3, rd, SYSTEM), '{} x{}, 0x{:x}, {}'.format(name, rd, csr, rs1))
        if random.random() < 0.5:
            other = self.reg()
            self.p.emit(r_type(0, rd, rd, 0, other, OP), 'ADD x{}, x{}, x{}  (uses the CSR value)'.format(other, rd, rd))

    def emit_fp(self):
        d = int(random.random() < D_PROB)                # fmt: 0 = S, 1 = D (Unpriv §21.4)
        sfx = '.D' if d else '.S'
        roll = random.random()
        fd, fs1, fs2 = random.randint(0, 31), random.randint(0, 31), random.randint(0, 31)
        rm = random.choice(ROUND_MODES)
        if roll < 0.22:
            name = random.choice(list(FP_ARITH))
            self.p.emit(r_type(FP_ARITH[name] | d, fs2, fs1, rm, fd, OP_FP),
                        '{}{} f{}, f{}, f{}, rm={}'.format(name, sfx, fd, fs1, fs2, rm))
        elif roll < 0.28:
            name = random.choice(list(FP_FMA))
            fs3 = random.randint(0, 31)
            self.p.emit(r_type((fs3 << 2) | d, fs2, fs1, rm, fd, FP_FMA[name]),
                        '{}{} f{}, f{}, f{}, f{}, rm={}'.format(name, sfx, fd, fs1, fs2, fs3, rm))
        elif roll < 0.32:
            self.p.emit(r_type(0b0101100 | d, 0, fs1, rm, fd, OP_FP), 'FSQRT{} f{}, f{}, rm={}'.format(sfx, fd, fs1, rm))
        elif roll < 0.40:
            name = random.choice(list(FP_SGNJ))
            self.p.emit(r_type(0b0010000 | d, fs2, fs1, FP_SGNJ[name], fd, OP_FP),
                        '{}{} f{}, f{}, f{}'.format(name, sfx, fd, fs1, fs2))
        elif roll < 0.46:
            name = random.choice(list(FP_MINMAX))
            self.p.emit(r_type(0b0010100 | d, fs2, fs1, FP_MINMAX[name], fd, OP_FP),
                        '{}{} f{}, f{}, f{}'.format(name, sfx, fd, fs1, fs2))
        elif roll < 0.55:
            name = random.choice(list(FP_CMP))
            rd = self.reg()
            self.p.emit(r_type(0b1010000 | d, fs2, fs1, FP_CMP[name], rd, OP_FP),
                        '{}{} x{}, f{}, f{}'.format(name, sfx, rd, fs1, fs2))
        elif roll < 0.62:
            rd, unsigned = self.reg(), random.randint(0, 1)
            wide = self.xlen == 64 and random.random() < 0.4              # FCVT.L[U].fmt: RV64 only
            self.p.emit(r_type(0b1100000 | d, (2 if wide else 0) | unsigned, fs1, rm, rd, OP_FP),
                        'FCVT.{}{}{} x{}, f{}, rm={}'.format('L' if wide else 'W', 'U' if unsigned else '', sfx, rd, fs1, rm))
        elif roll < 0.69:
            rs1, unsigned = self.src(), random.randint(0, 1)
            wide = self.xlen == 64 and random.random() < 0.4              # FCVT.fmt.L[U]: RV64 only
            self.p.emit(r_type(0b1101000 | d, (2 if wide else 0) | unsigned, rs1, rm, fd, OP_FP),
                        'FCVT{}.{}{} f{}, x{}, rm={}'.format(sfx, 'L' if wide else 'W', 'U' if unsigned else '', fd, rs1, rm))
        elif roll < 0.76:
            # FCVT.S.D (fmt S, rs2 = D) / FCVT.D.S (fmt D, rs2 = S), Unpriv §21.5
            self.p.emit(r_type(0b0100000 | d, 1 - d, fs1, rm, fd, OP_FP),
                        'FCVT.D.S f{}, f{}, rm={}'.format(fd, fs1, rm) if d else
                        'FCVT.S.D f{}, f{}, rm={}'.format(fd, fs1, rm))
        elif roll < 0.84:
            rd = self.reg()
            if d and self.xlen == 32:
                d, sfx = 0, '.W'                                        # FMV.X.D: RV64 only
            self.p.emit(r_type(0b1110000 | d, 0, fs1, 0, rd, OP_FP),
                        'FMV.X.{} x{}, f{}'.format('D' if d else 'W', rd, fs1))
        elif roll < 0.91:
            rd = self.reg()
            self.p.emit(r_type(0b1110000 | d, 0, fs1, 1, rd, OP_FP), 'FCLASS{} x{}, f{}'.format(sfx, rd, fs1))
        else:
            rs1 = self.src()
            if d and self.xlen == 32:
                d = 0                                                   # FMV.D.X: RV64 only
            self.p.emit(r_type(0b1111000 | d, 0, rs1, 0, fd, OP_FP),
                        'FMV.{}.X f{}, x{}'.format('D' if d else 'W', fd, rs1))

    def emit_system(self):
        roll = random.random()
        if roll < 0.30:
            self.p.emit(i_type(0, 0, 0, 0, SYSTEM), 'ECALL')
        elif roll < 0.50:
            self.emit_c(i_type(1, 0, 0, 0, SYSTEM), 'EBREAK', C_EBREAK)
        elif roll < 0.58:
            self.p.emit(i_type(0, 0, 1, 0, MISC_MEM), 'FENCE.I')
        elif roll < 0.65:
            self.p.emit(i_type(0x0FF, 0, 0, 0, MISC_MEM), 'FENCE')
        elif roll < 0.75 and self.interrupts:
            self.emit_wfi()
        elif roll < 0.75:
            self.p.emit(i_type(0x0FF, 0, 0, 0, MISC_MEM), 'FENCE')
        else:
            rd = self.reg()
            illegal = [
                ('0' * 32, 'ILLEGAL (all zero)'),
                (r_type(0b0000010, self.src(), self.src(), 0, rd, OP), 'ILLEGAL (R-type funct7)'),
                (b_type(8, 0, 0, 2), 'ILLEGAL (branch funct3 010)'),
                (i_type(0, BASE_REG, 7, rd, LOAD), 'ILLEGAL (load funct3 111)'),
                (s_type(0, 0, BASE_REG, 4, STORE), 'ILLEGAL (store funct3 100)'),
                (i_type(0, 0, 1, 0, JALR_OP), 'ILLEGAL (JALR funct3)'),
                (i_type(0, 0, 7, 0, MISC_MEM), 'ILLEGAL (MISC-MEM funct3 111)'),
                (amo_type(0b00101, self.src(), BASE_REG, 2, rd), 'ILLEGAL (AMO funct5 00101)'),
                (amo_type(LR_F5, random.randint(1, 31), BASE_REG, 2, rd), 'ILLEGAL (LR.W rs2 != x0)'),
                (amo_type(AMO_OPS['AMOADD'], self.src(), BASE_REG, 0, rd), 'ILLEGAL (AMO funct3 000)'),
                (i_type(0x7FF, 0, 0, 0, SYSTEM), 'ILLEGAL (SYSTEM imm)'),
                (i_type(0x300, 0, 4, rd, SYSTEM), 'ILLEGAL (SYSTEM funct3 100)'),
                (SFENCE_VMA, 'SFENCE.VMA (illegal on RV64, in U, in S with TVM)'),
                (r_type(0b1111111, 0, 0, 0, 0, OP_FP), 'ILLEGAL (FP funct7)'),
                (r_type(0b0000000, 1, 2, 5, 3, OP_FP), 'ILLEGAL (FP reserved rm)'),
                (r_type(0b0000010, 1, 2, 0, 3, OP_FP), 'ILLEGAL (FP fmt 10)'),
                (r_type(0b0000011, 1, 2, 0, 3, OP_FP), 'ILLEGAL (FP fmt 11)'),
                (r_type((random.randint(0, 31) << 2) | 3, 1, 2, 0, 3, FP_FMA['FMADD']), 'ILLEGAL (FMADD fmt 11)'),
                (i_type(0, BASE_REG, 0, rd, LOAD_FP), 'ILLEGAL (LOAD-FP width 000)'),
                (s_type(0, 0, BASE_REG, 4, STORE_FP), 'ILLEGAL (STORE-FP width 100)'),
                (r_type(0b0100000, 2, 1, 0, 3, OP_FP), 'ILLEGAL (FCVT.S.D rs2 = 2)'),
                (r_type(0b0100000, 0, 1, 0, 3, OP_FP), 'ILLEGAL (FCVT.S.S)'),
                (r_type(0b0100001, 1, 1, 0, 3, OP_FP), 'ILLEGAL (FCVT.D.D)'),
                (r_type(0b0100001, 0, 1, random.choice([5, 6]), 3, OP_FP), 'ILLEGAL (FCVT.D.S reserved rm, Unpriv §20.2)'),
                (r_type(0b1101001, random.randint(0, 1), self.src(), random.choice([5, 6]), random.randint(0, 31), OP_FP),
                 'ILLEGAL (FCVT.D.W[U] reserved rm, Unpriv §20.2)'),
                (i_type(0x020 if self.xlen == 32 else 0x800, self.src(), 1, rd, OP_IMM),
                 'ILLEGAL (shift-immediate encoding)'),
            ]
            if self.xlen == 32:
                illegal += [(r_type(0, self.src(), self.src(), 0, rd, OP_32), 'OP-32 (illegal on RV32)'),
                            (i_type(0, BASE_REG, 3, rd, LOAD), 'LD (illegal on RV32)'),
                            (amo_type(AMO_OPS['AMOADD'], self.src(), BASE_REG, 3, rd), 'AMOADD.D (illegal on RV32)'),
                            (r_type(0b1110001, 0, random.randint(0, 31), 0, rd, OP_FP), 'FMV.X.D (illegal on RV32)'),
                            (r_type(0b1111001, 0, self.src(), 0, random.randint(0, 31), OP_FP), 'FMV.D.X (illegal on RV32)'),
                            (r_type(0b1100001, 2 + random.randint(0, 1), random.randint(0, 31), 0, rd, OP_FP),
                             'FCVT.L[U].D (illegal on RV32)'),
                            (r_type(0b1101001, 2 + random.randint(0, 1), self.src(), 0, random.randint(0, 31), OP_FP),
                             'FCVT.D.L[U] (illegal on RV32)')]
            self.p.emit(*random.choice(illegal))

    # ── templates ─────────────────────────────────────────────────────────────
    def emit_forward_branch(self, budget):
        name = random.choice(list(BRANCHES))
        skip = random.randint(0, min(4, budget))
        target = 'fwd{}'.format(len(self.p.words))
        rs1, rs2 = self.src(), self.src()
        if random.random() < 0.3:
            rs2 = 0
        if name in ('BEQ', 'BNE') and rs2 == 0 and is_c(rs1) and not self.no_c and random.random() < C_PROB:
            self.p.emit_fixup(target, lambda off, n=name, a=rs1:
                              (c_b('110' if n == 'BEQ' else '111', a, off), '{} x{}, x0, {:+d}  (RVC)'.format(n, a, off)), 16)
        else:
            self.p.emit_fixup(target, lambda off, n=name, a=rs1, b=rs2:
                              (b_type(off, b, a, BRANCHES[n]), '{} x{}, x{}, {:+d}'.format(n, a, b, off)))
        for _ in range(skip):
            self.emit_simple()
        self.p.label(target)
        return skip + 1

    def emit_forward_jal(self, budget):
        skip = random.randint(0, min(3, budget))
        target = 'jal{}'.format(len(self.p.words))
        rd = random.choice(FREE_GPRS + [0])
        if random.random() < 0.3:
            rd = random.choice([0, 1])
        if (rd == 0 or (rd == 1 and self.xlen == 32)) and not self.no_c and random.random() < C_PROB:
            # C.J, or C.JAL (RV32)
            self.p.emit_fixup(target, lambda off, d=rd:
                              (c_j('101' if d == 0 else '001', off), 'JAL x{}, {:+d}  (RVC)'.format(d, off)), 16)
        else:
            self.p.emit_fixup(target, lambda off, d=rd: (j_type(off, d), 'JAL x{}, {:+d}'.format(d, off)))
        for _ in range(skip):
            self.emit_simple()
        self.p.label(target)
        return skip + 1

    def emit_jalr(self, budget):
        """AUIPC + JALR forward; a +2 target is the instruction after a C.NOP (Unpriv §27.1: IALIGN = 16)."""
        skip = random.randint(0, min(3, budget))
        extra = 2 if random.random() < 0.1 else random.choice([0, 1])    # bit 0 is cleared by JALR
        rd = random.choice(FREE_GPRS + [0])
        if random.random() < 0.3:
            rd = random.choice([0, 1])
        target = 'jalr{}'.format(len(self.p.words))
        use_c = rd in (0, 1) and not self.no_c and random.random() < C_PROB
        self.p.emit(u_type(0, JALR_REG, AUIPC_OP), 'AUIPC x{}, 0'.format(JALR_REG))
        if use_c:        # ADDI x25, x25, offset; C.JR / C.JALR x25
            self.p.emit_fixup(target, lambda off, e=extra:
                              (i_type(off + 4 + e, JALR_REG, 0, JALR_REG, OP_IMM),
                               'ADDI x{0}, x{0}, {1}'.format(JALR_REG, off + 4 + e)))
            self.p.emit('100' + str(rd) + bits(JALR_REG, 5) + '0000010', 'C.{} x{}'.format('JALR' if rd else 'JR', JALR_REG))
        else:
            self.p.emit_fixup(target, lambda off, d=rd, e=extra:
                              (i_type(off + 4 + e, JALR_REG, 0, d, JALR_OP),
                               'JALR x{}, {}(x{})'.format(d, off + 4 + e, JALR_REG)))
        for _ in range(skip):
            self.emit_simple()
        self.p.label(target)
        if extra == 2:
            self.p.emit(C_NOP, 'C.NOP  (the JALR lands 2 bytes after the label, on the next instruction)')
        return skip + 2 + use_c + (extra == 2)

    def emit_pa_fault(self, budget, vm=False):
        """An access through x25: outside RAM, fetch (1), load/LR (5), store/SC/AMO (7); with vm (RV32)
        into a test page or a faulting root entry instead (also page faults 12/13/15)."""
        if budget < 4:
            return 0
        p = self.p
        kind = random.choice(['fetch', 'fetch', 'load', 'store', 'amo', 'lr', 'sc'] + (['load'] if vm else []))
        size = 8 if (self.xlen == 64 and random.random() < 0.4) else 4
        f3, sfx = (3, '.D') if size == 8 else (2, '.W')
        if vm:      # a fetch lands on the JALR x0, 0(x25) at offset 0 of VM_PAGE; data stays off its cache line
            page = random.choice([self.vm_test_va + 4096 * n for n in range(8)] + self.vm_fault_vas)
            self.li(JALR_REG, page + (0 if kind == 'fetch' else random.randrange(64, 4096, 8)))
        else:
            self.li(JALR_REG, MEM_BYTES + 8 * random.randrange(8))
        if kind == 'fetch':
            p.emit(i_type(0, JALR_REG, 0, JALR_REG, JALR_OP), 'JALR x{0}, 0(x{0})  (fetch through x25)'.format(JALR_REG))
        elif kind == 'load':
            rd = self.reg()
            p.emit(i_type(0, JALR_REG, f3, rd, LOAD), 'L{} x{}, 0(x{})'.format('D' if size == 8 else 'W', rd, JALR_REG))
        elif kind == 'store':
            rs2 = self.src()
            p.emit(s_type(0, rs2, JALR_REG, f3, STORE), 'S{} x{}, 0(x{})'.format('D' if size == 8 else 'W', rs2, JALR_REG))
        else:
            rd, rs2 = self.reg(), self.src()
            if kind == 'lr':
                p.emit(amo_type(LR_F5, 0, JALR_REG, f3, rd), 'LR{} x{}, (x{})'.format(sfx, rd, JALR_REG))
            elif kind == 'sc':
                p.emit(amo_type(SC_F5, rs2, JALR_REG, f3, rd), 'SC{} x{}, x{}, (x{})'.format(sfx, rd, rs2, JALR_REG))
            else:
                name = random.choice(list(AMO_OPS))
                p.emit(amo_type(AMO_OPS[name], rs2, JALR_REG, f3, rd), '{}{} x{}, x{}, (x{})'.format(name, sfx, rd, rs2, JALR_REG))
        return 3

    def emit_wfi(self):
        """WFI after enabling a wake source, optionally with MIE = 0 and a producer/consumer around it."""
        start = len(self.p.words)
        # WFI sleeps until mip & mie != 0: enable MSIE first (software pulses wake it).
        # With MIE = 0 the wake takes no trap, so the held consumer commits with the
        # operand refreshed from its producer (an MIE = 1 wake re-executes it).
        mie_off = random.random() < 0.5
        if mie_off:
            self.p.emit(i_type(0x300, 8, 7, 0, SYSTEM), 'CSRRCI x0, mstatus, 8  (WFI with MIE = 0)')
        self.p.emit(i_type(0x304, 8, 6, 0, SYSTEM), 'CSRRSI x0, mie, 8')
        rd = self.reg() if random.random() < 0.8 else 0
        if rd:
            imm = random.randint(1, 2047)
            self.p.emit(i_type(imm, rd, 0, rd, OP_IMM), 'ADDI x{}, x{}, {}  (producer before WFI)'.format(rd, rd, imm))
        self.p.emit(i_type(0x105, 0, 0, 0, SYSTEM), 'WFI')
        if rd:
            other = self.reg()
            self.p.emit(r_type(0, rd, rd, 0, other, OP), 'ADD x{}, x{}, x{}  (held behind WFI)'.format(other, rd, rd))
        if mie_off:
            self.p.emit(i_type(0x300, 8, 6, 0, SYSTEM), 'CSRRSI x0, mstatus, 8')
        return len(self.p.words) - start

    def emit_mstatus(self):
        """mstatus write with MPP 00/01/10/11 (WARL: only 11 stays M), random MPRV/TW/SUM/MXR/TVM, read back;
        with MPRV, 1-3 data accesses (RV32: some through the test pages), then MPRV is cleared."""
        start = len(self.p.words)
        mpp = random.randint(0, 3)
        mprv = random.getrandbits(1)
        value = (mpp << 11) | (mprv << 17) | (random.getrandbits(1) << 21) | \
                (random.getrandbits(1) << 7) | (8 if self.interrupts else 0)
        value |= random.choice([0, 1, 1, 2, 2, 3, 3, 3, 3, 3]) << 13     # FS: Off in 10 % of the writes
        value |= random.getrandbits(3) << 18                             # SUM, MXR, TVM (read 0 on RV64)
        self.li(28, value)
        rd = self.reg()
        self.p.emit(i_type(0x300, 28, 1, rd, SYSTEM), 'CSRRW x{}, mstatus, x28  (MPP={:02b})'.format(rd, mpp))
        rd = self.reg()
        self.p.emit(i_type(0x300, 0, 2, rd, SYSTEM), 'CSRRS x{}, mstatus, x0'.format(rd))
        if mprv:
            for _ in range(random.randint(1, 3)):
                if random.getrandbits(1):
                    self.emit_pa_fault(4, vm=True)
                else:
                    self.emit_mem()
            self.li(28, MSTATUS_MPRV)
            self.p.emit(i_type(0x300, 28, 3, 0, SYSTEM), 'CSRRC x0, mstatus, x28  (clear MPRV)')
        return len(self.p.words) - start

    def emit_root0(self, user):
        """root[0] (identity (mega)page over code, data and tables) gets U = the next window's mode."""
        p = self.p
        p.emit(u_type(VM_ROOT >> 12, JALR_REG, LUI_OP), 'LUI x{}, 0x{:x}'.format(JALR_REG, VM_ROOT >> 12))
        p.emit(i_type(VM_LEAF | (0x10 if user else 0), 0, 0, 28, OP_IMM), 'ADDI x28, x0, 0x{:x}'.format(VM_LEAF | (0x10 if user else 0)))
        p.emit(s_type(0, 28, JALR_REG, 2, STORE), 'SW x28, 0(x{})  (root[0], U = {})'.format(JALR_REG, int(user)))
        p.emit(SFENCE_VMA, 'SFENCE.VMA x0, x0  (before any access through it)')

    def emit_pmp_data(self, offset):
        """Probe a configured region with ordinary aligned data accesses."""
        for _ in range(random.randint(2, 4)):
            if random.getrandbits(1):
                rd = self.reg()
                self.p.emit(i_type(offset, BASE_REG, 2, rd, LOAD), f'LW x{rd}, {offset}(x{BASE_REG})  (PMP probe)')
            else:
                rs = self.src()
                self.p.emit(s_type(offset, rs, BASE_REG, 2, STORE), f'SW x{rs}, {offset}(x{BASE_REG})  (PMP probe)')

    def emit_pmp_window(self, budget):
        if budget < 72 or self.data_bytes < 64:
            return 0
        p = self.p
        start = len(p.words)

        def put(csr, value):
            self.li(28, value)
            p.emit(i_type(csr, 28, 1, 0, SYSTEM), f'CSRW 0x{csr:x}, x28')

        def fence():
            p.emit(SFENCE_VMA, 'SFENCE.VMA x0, x0')

        put(0x3BF, -1)
        cfg15 = 0x3A3 if self.xlen == 32 else 0x3A2
        self.li(28, 0x1f000000)
        if self.xlen == 64:
            p.emit(i_type(32, 28, 1, 28, OP_IMM), 'SLLI x28, x28, 32')
        p.emit(i_type(cfg15, 28, 1, 0, SYSTEM), 'CSRW pmpcfg (entry 15), x28')

        # TOR 0 starts at PA zero. Keep code executable while testing its data permissions.
        base = MEM_BYTES - random.randrange(64, self.data_bytes + 1, 32)
        cfg = 0
        for i in range(3):
            a = random.randrange(4) if i != 1 else random.choice([1, 2, 3])
            perms = random.randrange(8)
            if i == 0 and a == 1:
                perms |= 5    # R too, the walker reads the tables below base as S loads
            region = base + 16 * i
            addr = (region >> 2) | (random.randrange(2) if a == 3 else 0)
            put(0x3B0 + i, addr)
            cfg |= (a << 3 | perms) << (8 * i)
            if i == 1:
                offset = region - MEM_BYTES - (4 if a == 1 else 0)
        put(0x3A0, cfg)
        p.emit(i_type(0x3A0, 0, 2, self.reg(), SYSTEM), 'CSRR pmpcfg0  (WARL readback)')
        fence()

        if random.getrandbits(1):
            self.li(28, MSTATUS_MPP | MSTATUS_MPRV)
            p.emit(i_type(0x300, 28, 3, 0, SYSTEM), 'CSRRC x0, mstatus, x28  (clear MPP, MPRV)')
            mpp = random.choice([0, 0x800])
            self.emit_root0(user=not mpp)       # RV32: the probes translate through root[0] with MPP's U bit
            self.li(28, (1 << 17) | mpp)
            p.emit(i_type(0x300, 28, 2, 0, SYSTEM), 'CSRRS x0, mstatus, x28  (MPRV with U/S MPP)')
            self.emit_pmp_data(offset)
            self.li(28, 1 << 17)
            p.emit(i_type(0x300, 28, 3, 0, SYSTEM), 'CSRRC x0, mstatus, x28  (clear MPRV)')

        remaining = budget - (len(p.words) - start) - 14
        if remaining >= 80 and random.getrandbits(1):
            self.emit_s_window(remaining, offset)
        else:
            self.emit_user_window(remaining, offset)
        put(0x3B0, -1)
        put(0x3A0, 0x1f)
        p.emit(i_type(cfg15, 0, 1, 0, SYSTEM), 'CSRW pmpcfg (entry 15), x0')
        fence()
        return len(p.words) - start

    def emit_user(self):
        """One U-mode instruction: no ECALL (it would leave U early)."""
        if random.random() < 0.5:
            self.emit_pa_fault(4, vm=True)
            return
        roll = random.random()
        if roll < 0.25:
            csr = random.choice([0xC00, 0xC01, 0xC02] + ([0xC80, 0xC81, 0xC82] if self.xlen == 32 else []))
            rd = self.reg()
            self.p.emit(i_type(csr, 0, 2, rd, SYSTEM), 'CSRRS x{}, 0x{:x}, x0  (counter read in U)'.format(rd, csr))
        elif roll < 0.45:
            csr = random.choice(M_CSRS + (M_CSRS_RV32 if self.xlen == 32 else []))
            rd = self.reg()
            self.p.emit(i_type(csr, 0, 2, rd, SYSTEM), 'CSRRS x{}, 0x{:x}, x0  (M CSR in U: illegal)'.format(rd, csr))
        elif roll < 0.55:
            self.emit_csr()            # M CSRs and writes to counters trap, fflags/frm/fcsr work
        elif roll < 0.62:
            options = [(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET (illegal in U)'),
                       (i_type(0x102, 0, 0, 0, SYSTEM), 'SRET (illegal in U)'),
                       (i_type(1, 0, 0, 0, SYSTEM), 'EBREAK')]
            if self.interrupts:        # mie.MSIE was set before MRET to U
                options.append((i_type(0x105, 0, 0, 0, SYSTEM), 'WFI (illegal in U if TW = 1)'))
            self.p.emit(*random.choice(options))
        elif roll < 0.75:
            self.emit_mem()
        elif roll < 0.88 and self.fp:
            self.emit_fp()
        else:
            self.emit_alu()

    def emit_user_window(self, budget, pmp_offset=None):
        """MRET to U-mode, user code, ECALL back to M (the handler sets MPP = M on mcause 8)."""
        if budget < 16:
            return 0
        p = self.p
        start = len(p.words)
        p.emit(i_type(0x300, 8, 7, 0, SYSTEM), 'CSRRCI x0, mstatus, 8  (no interrupt while mepc/MPP are set)')
        if self.interrupts:
            p.emit(i_type(0x304, 8, 6, 0, SYSTEM), 'CSRRSI x0, mie, 8  (wake source for WFI in U)')
        cen = random.randint(0, 7)
        p.emit(i_type(0x306, cen, 5, 0, SYSTEM), 'CSRRWI x0, mcounteren, {}'.format(cen))
        mpie = random.choice([0, 0x80])    # MPIE = 0: MIE = 0 in U (M interrupts are still taken)
        self.li(28, MSTATUS_MPP | mpie | MSTATUS_MPRV)
        p.emit(i_type(0x300, 28, 3, 0, SYSTEM), 'CSRRC x0, mstatus, x28  (MPP = U, MPRV = 0{})'.format(', MPIE = 0' if mpie else ''))
        # the S handler's code is a U page in this window: nothing may trap to S
        p.emit(i_type(0x303, 0, 1, 0, SYSTEM), 'CSRRW x0, mideleg, x0')
        self.emit_root0(user=True)
        p.emit(u_type(0, 28, AUIPC_OP), 'AUIPC x28, 0')
        p.emit(i_type(16, 28, 0, 28, OP_IMM), 'ADDI x28, x28, 16')
        p.emit(i_type(0x341, 28, 1, 0, SYSTEM), 'CSRRW x0, mepc, x28')
        p.emit(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET  (to U)')
        if pmp_offset is not None:
            self.emit_pmp_data(pmp_offset)
        for _ in range(random.randint(2, min(8, (budget - 12) // 2))):
            self.emit_user()
        p.emit(i_type(0, 0, 0, 0, SYSTEM), 'ECALL  (back to M)')
        if self.interrupts:
            p.emit(i_type(0x300, 8, 6, 0, SYSTEM), 'CSRRSI x0, mstatus, 8')
        return len(p.words) - start

    def emit_super(self):
        """One S-mode instruction (RV64: the window may SRET into U, then the same code runs there)."""
        if random.random() < 0.5:
            self.emit_pa_fault(4, vm=True)
            return
        roll = random.random()
        rd = self.reg()
        if roll < 0.15:
            csr = random.choice([0xC00, 0xC01, 0xC02] + ([0xC80, 0xC81, 0xC82] if self.xlen == 32 else []))
            self.p.emit(i_type(csr, 0, 2, rd, SYSTEM), 'CSRRS x{}, 0x{:x}, x0  (counter read in S)'.format(rd, csr))
        elif roll < 0.40:
            csr = random.choice(S_CSRS + [0x105])
            name = random.choice(list(CSR_OPS))
            f3 = CSR_OPS[name]
            rs1 = random.randint(0, 31) if f3 >= 5 else random.choice([0, self.src()])
            if csr == 0x105 or csr == 0x180:
                name, f3, rs1 = 'CSRRS', 2, 0
            self.p.emit(i_type(csr, rs1, f3, rd, SYSTEM), '{} x{}, 0x{:x}, {}  (S CSR)'.format(name, rd, csr, rs1))
        elif roll < 0.45:
            p = self.p     # SRET to the next instruction, in U or S as SPP says (illegal if TSR)
            # ponytail: SRETs to S only (U cannot fetch this S page); a U alias of the code would lift it
            p.emit(i_type(0x100, 0, 0, 28, OP_IMM), 'ADDI x28, x0, 0x100')
            p.emit(i_type(0x100, 28, 2, 0, SYSTEM), 'CSRRS x0, sstatus, x28  (SPP = S)')
            p.emit(u_type(0, 28, AUIPC_OP), 'AUIPC x28, 0')
            p.emit(i_type(16, 28, 0, 28, OP_IMM), 'ADDI x28, x28, 16')
            p.emit(i_type(0x141, 28, 1, 0, SYSTEM), 'CSRRW x0, sepc, x28')
            p.emit(i_type(0x102, 0, 0, 0, SYSTEM), 'SRET')
        elif roll < 0.50 and self.interrupts:
            self.p.emit(i_type(0x105, 0, 0, 0, SYSTEM), 'WFI  (mie.MSIE is the wake source)')
        elif roll < 0.60:
            self.emit_mem()
        elif roll < 0.70:
            self.emit_alu()
        else:
            self.emit_simple()

    def emit_s_window(self, budget, pmp_offset=None):
        """Random delegation/enables/stvec mode, MRET to S, S code, ECALL back to M (the M handler clears medeleg)."""
        if budget < 80:
            return 0
        p = self.p
        start = len(p.words)
        def put(csr, value, f3=1, note=''):    # x28 = value; CSRR{W,S,C} csr, x28
            self.li(28, value)
            p.emit(i_type(csr, 28, f3, 0, SYSTEM), '{} x0, 0x{:x}, x28  {}'.format({1: 'CSRRW', 2: 'CSRRS', 3: 'CSRRC'}[f3], csr, note))
        def read(csr):
            rd = self.reg()
            p.emit(i_type(csr, 0, 2, rd, SYSTEM), 'CSRRS x{}, 0x{:x}, x0'.format(rd, csr))
        def subset(mask, prob):
            return sum(b for b in (1 << i for i in range(32)) if mask & b and random.random() < prob)
        p.emit(i_type(0x300, 8, 7, 0, SYSTEM), 'CSRRCI x0, mstatus, 8  (no interrupt while mepc/MPP are set)')
        if self.interrupts:
            p.emit(i_type(0x304, 8, 6, 0, SYSTEM), 'CSRRSI x0, mie, 8  (wake source for WFI in S)')
        # Random legal delegation plus junk in the bits that must read back 0 (S ECALL stays undelegated)
        medeleg = subset(MEDELEG_MASK, random.choice([0, 0.3, 0.7])) | subset(0xB000, 0.6) | (random.getrandbits(32) & 0xFFF7FC00 if random.random() < 0.3 else 0)
        put(0x302, medeleg, note='(medeleg)')
        read(0x302)
        mideleg = subset(0x222, random.choice([0, 0.5, 1])) | (random.getrandbits(32) & ~0x222 if random.random() < 0.2 else 0)
        put(0x303, mideleg, note='(mideleg)')
        read(0x303)
        if self.interrupts:
            put(0x304, subset(0x222, random.choice([0.3, 0.7, 1])), 2, '(mie S bits)')
            if random.random() < 0.5:
                put(0x344, subset(0x222, 0.5), 2, '(mip software bits)')
        read(0x104)
        read(0x144)
        p.emit(i_type(0x306, random.randint(0, 7), 5, 0, SYSTEM), 'CSRRWI x0, mcounteren, ..')
        p.emit(i_type(0x106, random.randint(0, 7), 5, 0, SYSTEM), 'CSRRWI x0, scounteren, ..')
        mode = random.randint(0, 3)       # bit 1 is WARL: 2 -> direct, 3 -> vectored
        put(0x105, p.labels['stab'] | mode, note='(stvec, mode {})'.format(mode))
        read(0x105)
        put(0x300, MSTATUS_MPP | TSR | 0x100 | 0x22 | 0x80 | MSTATUS_MPRV, 3, '(MPP/TSR/SPP/SIE/SPIE/MPIE/MPRV cleared)')
        self.emit_root0(user=False)
        set_bits = 0x800 | (0x2 if random.random() < 0.8 else 0) | (0x20 if random.random() < 0.5 else 0) | \
                   (0x100 if random.random() < 0.3 else 0) | \
                   (0x80 if random.random() < 0.5 else 0)
        if not medeleg and not mideleg & 0x222 and random.random() < 0.5:
            set_bits |= TSR     # SRET traps in S, so the S handler (which ends in SRET) must never run
        put(0x300, set_bits, 2, '(MPP = S)')
        p.emit(u_type(0, 28, AUIPC_OP), 'AUIPC x28, 0')
        p.emit(i_type(16, 28, 0, 28, OP_IMM), 'ADDI x28, x28, 16')
        p.emit(i_type(0x341, 28, 1, 0, SYSTEM), 'CSRRW x0, mepc, x28')
        p.emit(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET  (to S)')
        if pmp_offset is not None:
            self.emit_pmp_data(pmp_offset)
        for _ in range(random.randint(3, min(10, (budget - 62) // 6))):
            self.emit_super()
        p.emit(i_type(0, 0, 0, 0, SYSTEM), 'ECALL  (back to M; from U if SRET left S and medeleg[8] is set)')
        p.emit(i_type(0, 0, 0, 0, SYSTEM), 'ECALL  (second ECALL: the S handler resumes in S)')
        put(0x300, TSR, 3, '(TSR cleared)')
        if self.interrupts:
            p.emit(i_type(0x300, 8, 6, 0, SYSTEM), 'CSRRSI x0, mstatus, 8')
        return len(p.words) - start

    def emit_fs_off(self):
        """FS = Off: FP instructions and fflags/frm/fcsr accesses trap; FS = Initial afterwards."""
        p = self.p
        start = len(p.words)
        self.li(28, MSTATUS_FS)
        p.emit(i_type(0x300, 28, 3, 0, SYSTEM), 'CSRRC x0, mstatus, x28  (FS = Off)')
        for _ in range(random.randint(1, 3)):
            if random.random() < 0.7:
                self.emit_fp()
            else:
                csr, rd = random.choice([0x001, 0x002, 0x003]), self.reg()
                p.emit(i_type(csr, 0, 2, rd, SYSTEM), 'CSRRS x{}, 0x{:x}, x0  (FP CSR with FS = Off)'.format(rd, csr))
        self.li(28, 1 << 13)
        p.emit(i_type(0x300, 28, 2, 0, SYSTEM), 'CSRRS x0, mstatus, x28  (FS = Initial)')
        return len(p.words) - start

    def emit_loop(self, budget):
        if self.in_loop or budget < 6:
            return 0
        self.in_loop = True
        iterations = random.randint(1, 4)
        self.p.emit(i_type(iterations, 0, 0, LOOP_REG, OP_IMM), 'ADDI x{}, x0, {}'.format(LOOP_REG, iterations))
        start = self.p.size
        body = random.randint(1, min(5, budget - 4))
        for _ in range(body):
            self.emit_simple(allow_traps=False)
        self.p.emit(i_type(-1, LOOP_REG, 0, LOOP_REG, OP_IMM), 'ADDI x{}, x{}, -1'.format(LOOP_REG, LOOP_REG))
        off = start - self.p.size
        self.p.emit(b_type(off, 0, LOOP_REG, BRANCHES['BNE']), 'BNE x{}, x0, {:+d}'.format(LOOP_REG, off))
        self.in_loop = False
        self.stored = []         # (offset, size) of earlier stores, reused by loads
        return body + 3

    def emit_simple(self, allow_traps=True):
        roll = random.random()
        if roll < 0.45:
            self.emit_alu()
        elif roll < 0.65:
            self.emit_mem(allow_traps)
        elif roll < 0.80:
            self.emit_fp() if self.fp else self.emit_alu()
        elif roll < 0.88 and allow_traps:
            self.emit_csr()
        elif allow_traps:
            self.emit_system()
        else:
            self.emit_alu()

    def emit_vm_setup(self):
        """Prologue: page tables at VM_ROOT / VM_L0 (RV64: plus the pointer tables above), the test page's
        return JALR, then satp <- Sv32 (RV32) or Sv39/48/57 with a nonzero ASID (RV64)."""
        p = self.p
        w = self.xlen // 8      # PTE bytes
        def pte(offset, value):
            self.li(28, value)
            p.emit(s_type(offset, 28, JALR_REG, 2 if w == 4 else 3, STORE), 'S{} x28, {}(x{})  (PTE 0x{:x})'.format('W' if w == 4 else 'D', offset, JALR_REG, value))
        p.emit(u_type(VM_PAGE >> 12, JALR_REG, LUI_OP), 'LUI x{}, 0x{:x}'.format(JALR_REG, VM_PAGE >> 12))
        ret = int(i_type(0, JALR_REG, 0, 0, JALR_OP), 2)     # JALR x0, 0(x25): a fetch into a test page returns
        self.li(28, ret)
        p.emit(s_type(0, 28, JALR_REG, 2, STORE), 'SW x28, 0(x{})  (PTE 0x{:x})'.format(JALR_REG, ret))
        p.emit(i_type(0, 0, 1, 0, MISC_MEM), 'FENCE.I')
        p.emit(u_type(VM_ROOT >> 12, JALR_REG, LUI_OP), 'LUI x{}, 0x{:x}'.format(JALR_REG, VM_ROOT >> 12))
        roots = [VM_LEAF, VM_L0 >> 2 | 1, (1 << 10) | VM_LEAF | (random.getrandbits(1) << 4),
                 VM_L0 >> 2 | 0x41, MEM_BYTES >> 2 | 1]      # root[5..] stay 0 (RAM is cleared)
        for i, value in enumerate(roots):
            pte(w * i, value)
        root = VM_ROOT
        if self.xlen == 64:     # pointer chain down to the level-1 table
            for up in VM_UP_TABLES[:self.vm_mode + 1]:
                p.emit(u_type(up >> 12, JALR_REG, LUI_OP), 'LUI x{}, 0x{:x}'.format(JALR_REG, up >> 12))
                pte(0, root >> 2 | 1)
                root = up
        p.emit(u_type(VM_L0 >> 12, JALR_REG, LUI_OP), 'LUI x{}, 0x{:x}'.format(JALR_REG, VM_L0 >> 12))
        far = random.randrange(8)                            # the test page whose leaf PA is beyond RAM
        for n in range(8):
            flags = sum(b for b, prob in ((0x01, 0.85), (0x02, 0.5), (0x04, 0.5), (0x08, 0.5), (0x10, 0.5),
                                          (0x40, 0.85), (0x80, 0.7)) if random.random() < prob)   # V R W X U A D
            pte(w * n, MEM_BYTES >> 2 | VM_LEAF | (flags & 0x10) if n == far else VM_PAGE >> 2 | flags)
        if self.xlen == 32:
            self.li(28, 0x80000000 | VM_ROOT >> 12)
            p.emit(i_type(0x180, 28, 1, 0, SYSTEM), 'CSRRW x0, satp, x28  (Sv32, root 0x{:x})'.format(VM_ROOT))
        else:
            asid = random.randint(1, 0xFFFF)
            self.li(28, (8 + self.vm_mode) << 16 | asid)       # MODE 8 Sv39, 9 Sv48, 10 Sv57
            p.emit(i_type(44, 28, 1, 28, OP_IMM), 'SLLI x28, x28, 44')
            self.li(JALR_REG, root >> 12)
            p.emit(r_type(0, JALR_REG, 28, 6, 28, OP), 'OR x28, x28, x{}'.format(JALR_REG))
            p.emit(i_type(0x180, 28, 1, 0, SYSTEM), 'CSRRW x0, satp, x28  (Sv{}, ASID 0x{:x}, root 0x{:x})'.format(39 + 9 * self.vm_mode, asid, root))
        p.emit(SFENCE_VMA, 'SFENCE.VMA x0, x0')

    # ── whole program ─────────────────────────────────────────────────────────
    def generate(self):
        p = self.p
        p.emit_fixup('start', lambda off: (j_type(off, 0), 'JAL x0, start'))
        # trap handler at HANDLER_ADDR: skip a faulting instruction, return to
        # an interrupted one
        p.emit(i_type(0x342, 0, 2, 29, SYSTEM), 'CSRRS x29, mcause, x0')
        p.emit(i_type(-1, 29, 0, 30, OP_IMM), 'ADDI x30, x29, -1')
        p.emit(b_type(12, 0, 30, BRANCHES['BEQ']), 'BEQ x30, x0, +12  (fetch access fault)')
        p.emit(i_type(-12, 29, 0, 30, OP_IMM), 'ADDI x30, x29, -12')
        p.emit(b_type(12, 0, 30, BRANCHES['BNE']), 'BNE x30, x0, +12  (not a fetch access/page fault)')
        p.emit(i_type(0x341, JALR_REG, 1, 0, SYSTEM), 'CSRRW x0, mepc, x{}  (fetch fault: resume after the JALR)'.format(JALR_REG))
        p.emit(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET')
        p.emit(i_type(0x341, 0, 2, 30, SYSTEM), 'CSRRS x30, mepc, x0')
        p.emit(b_type(68, 0, 29, BRANCHES['BLT']), 'BLT x29, x0, +68  (interrupt: clear software mip, return to it)')
        p.emit(i_type(0, 30, 5, 29, LOAD), 'LHU x29, 0(x30)  (first parcel of the instruction)')
        p.emit(i_type(3, 29, 7, 29, OP_IMM), 'ANDI x29, x29, 3')
        p.emit(i_type(-3, 29, 0, 29, OP_IMM), 'ADDI x29, x29, -3  (0: 32-bit instruction)')
        p.emit(i_type(2, 30, 0, 30, OP_IMM), 'ADDI x30, x30, 2')
        p.emit(b_type(8, 0, 29, BRANCHES['BNE']), 'BNE x29, x0, +8  (16-bit instruction)')
        p.emit(i_type(2, 30, 0, 30, OP_IMM), 'ADDI x30, x30, 2')
        p.emit(i_type(0x341, 30, 1, 0, SYSTEM), 'CSRRW x0, mepc, x30')
        p.emit(i_type(0x342, 0, 2, 29, SYSTEM), 'CSRRS x29, mcause, x0')
        p.emit(i_type(-8, 29, 0, 30, OP_IMM), 'ADDI x30, x29, -8')
        p.emit(i_type(2, 30, 3, 30, OP_IMM), 'SLTIU x30, x30, 2  (ECALL from U or S)')
        p.emit(b_type(20, 0, 30, BRANCHES['BEQ']), 'BEQ x30, x0, +20  (not an ECALL from U/S)')
        self.li(30, MSTATUS_MPP)
        p.emit(i_type(0x300, 30, 2, 0, SYSTEM), 'CSRRS x0, mstatus, x30  (ECALL from U/S: return to M)')
        p.emit(i_type(0x302, 0, 1, 0, SYSTEM), 'CSRRW x0, medeleg, x0')
        p.emit(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET')
        self.li(30, 0x222)
        p.emit(i_type(0x344, 30, 3, 0, SYSTEM), 'CSRRC x0, mip, x30  (software SSIP/STIP/SEIP would fire again)')
        p.emit(i_type(0x302, 0, 0, 0, SYSTEM), 'MRET')
        # S handler: every vector slot jumps to the one body (S_HANDLER_REGS, never touched by the M handler)
        p.label('stab')
        for _ in range(10):
            p.emit_fixup('smain', lambda off: (j_type(off, 0), 'JAL x0, smain  ({:+d})'.format(off)))
        p.label('smain')
        p.emit(i_type(0x142, 0, 2, 22, SYSTEM), 'CSRRS x22, scause, x0')
        # a fetch fault first: sepc is not readable, so its parcel is never read
        p.emit(i_type(-1, 22, 0, 23, OP_IMM), 'ADDI x23, x22, -1')
        p.emit(b_type(12, 0, 23, BRANCHES['BEQ']), 'BEQ x23, x0, +12  (fetch access fault)')
        p.emit(i_type(-12, 22, 0, 23, OP_IMM), 'ADDI x23, x22, -12')
        p.emit(b_type(12, 0, 23, BRANCHES['BNE']), 'BNE x23, x0, +12  (not a fetch access/page fault)')
        p.emit(i_type(0x141, JALR_REG, 1, 0, SYSTEM), 'CSRRW x0, sepc, x{}  (fetch fault: resume after the JALR)'.format(JALR_REG))
        p.emit(i_type(0x102, 0, 0, 0, SYSTEM), 'SRET')
        p.emit(i_type(0x141, 0, 2, 23, SYSTEM), 'CSRRS x23, sepc, x0')
        p.emit(b_type(56, 0, 22, BRANCHES['BLT']), 'BLT x22, x0, +56  (interrupt: disable it, return to it)')
        p.emit(i_type(0, 23, 5, 22, LOAD), 'LHU x22, 0(x23)  (first parcel of the instruction)')
        p.emit(i_type(3, 22, 7, 22, OP_IMM), 'ANDI x22, x22, 3')
        p.emit(i_type(-3, 22, 0, 22, OP_IMM), 'ADDI x22, x22, -3  (0: 32-bit instruction)')
        p.emit(i_type(2, 23, 0, 23, OP_IMM), 'ADDI x23, x23, 2')
        p.emit(b_type(8, 0, 22, BRANCHES['BNE']), 'BNE x22, x0, +8  (16-bit instruction)')
        p.emit(i_type(2, 23, 0, 23, OP_IMM), 'ADDI x23, x23, 2')
        p.emit(i_type(0x141, 23, 1, 0, SYSTEM), 'CSRRW x0, sepc, x23')
        p.emit(i_type(0x142, 0, 2, 22, SYSTEM), 'CSRRS x22, scause, x0')
        p.emit(i_type(-8, 22, 0, 23, OP_IMM), 'ADDI x23, x22, -8')
        p.emit(b_type(28, 0, 23, BRANCHES['BNE']), 'BNE x23, x0, +28  (not an ECALL from U)')
        p.emit(i_type(0x100, 0, 0, 23, OP_IMM), 'ADDI x23, x0, 0x100')
        p.emit(i_type(0x100, 23, 2, 0, SYSTEM), 'CSRRS x0, sstatus, x23  (ECALL from U: resume in S)')
        p.emit(i_type(0x102, 0, 0, 0, SYSTEM), 'SRET')
        p.emit(i_type(0x222, 0, 0, 23, OP_IMM), 'ADDI x23, x0, 0x222')
        p.emit(i_type(0x104, 23, 3, 0, SYSTEM), 'CSRRC x0, sie, x23')
        p.emit(i_type(0x102, 0, 0, 0, SYSTEM), 'SRET')
        p.emit(i_type(0x102, 0, 0, 0, SYSTEM), 'SRET')
        # prologue
        p.label('start')
        p.emit(i_type(0x305, HANDLER_ADDR, 5, 0, SYSTEM), 'CSRRWI x0, mtvec, {}'.format(HANDLER_ADDR))
        self.li(BASE_REG, MEM_BYTES)    # negative offsets access data at the top of RAM
        for r in FREE_GPRS:
            if random.random() < 0.7:
                self.li(r, self.interesting())
        self.li(28, 1 << 13)
        p.emit(i_type(0x300, 28, 2, 0, SYSTEM), 'CSRRS x0, mstatus, x28  (FS = Initial: FP code needs FS != Off)')
        for fr in range(32):
            if random.random() < 0.5:
                rs = random.choice(FREE_GPRS)
                p.emit(r_type(0b1111000, 0, rs, 0, fr, OP_FP), 'FMV.W.X f{}, x{}'.format(fr, rs))
        for fr in range(32):
            # double values from the integer corner patterns; the rest of the FPRs stay boxed or zero
            if random.random() < 0.3:
                rs = random.choice(FREE_GPRS)
                p.emit(r_type(0b1101001, 0, rs, 0, fr, OP_FP), 'FCVT.D.W f{}, x{}'.format(fr, rs))
        self.li(28, p.labels['stab'])
        p.emit(i_type(0x105, 28, 1, 0, SYSTEM), 'CSRRW x0, stvec, x28')
        frm = random.randint(0, 4)
        p.emit(i_type(0x002, frm, 5, 0, SYSTEM), 'CSRRWI x0, frm, {}'.format(frm))
        self.emit_vm_setup()
        if self.interrupts:
            self.li(28, (1 << 11) | (1 << 7) | (1 << 3))
            p.emit(i_type(0x304, 28, 2, 0, SYSTEM), 'CSRRS x0, mie, x28')
            p.emit(i_type(0x300, 8, 6, 0, SYSTEM), 'CSRRSI x0, mstatus, 8')
        # Reserve as much of the top 2 KiB as fits above this program, including
        # the last control-flow template and exit. Align for doublewords.
        self.data_bytes = min(2048, (MEM_BYTES - 4 * (len(p.words) + self.count + 8)) & ~7)
        if self.data_bytes < 8:
            raise SystemExit('program leaves no space for data in the shared 128 KiB RAM')
        # body
        body_end = len(p.words) + self.count
        while len(p.words) < body_end:
            body_end += self.straddle()
            budget = body_end - len(p.words)
            roll = random.random()
            n = 0
            if roll < 0.10:
                n = self.emit_forward_branch(budget)
            elif roll < 0.15:
                n = self.emit_forward_jal(budget)
            elif roll < 0.20:
                n = self.emit_jalr(budget)
            elif roll < 0.25:
                n = self.emit_loop(budget)
            elif roll < 0.33:
                n = self.emit_atomic(budget)
            elif roll < 0.38:
                n = self.emit_user_window(budget)
            elif roll < 0.43:
                n = self.emit_s_window(budget)
            elif roll < 0.45:
                n = self.emit_mstatus()
            elif roll < 0.47:
                n = self.emit_fs_off()
            elif roll < 0.50 and self.interrupts:
                n = self.emit_wfi()
            elif 0.50 <= roll < 0.60:
                n = self.emit_pa_fault(budget)
            elif 0.60 <= roll < 0.66:
                n = self.emit_pmp_window(budget)
            if n == 0:
                self.emit_simple()
        # end: self-loop
        p.emit(j_type(0, 0), 'JAL x0, 0  (end of program)')
        assert p.size <= MEM_BYTES - self.data_bytes
        p.resolve()
        return p.words


def write_outputs(words, out_dir, xlen, vm_mode=None):
    image = bytearray()
    for w in words:
        image += int(w[0], 2).to_bytes(len(w[0]) // 8, 'little')
    while len(image) % 4:
        image += b'\0\0'
    nwords = len(image) // 4
    with open(os.path.join(out_dir, 'binary1.txt'), 'w') as f:
        for i in range(nwords):
            f.write(format(int.from_bytes(image[4 * i:4 * i + 4], 'little'), '032b') + '\n')
    with open(os.path.join(out_dir, 'assembly1.s'), 'w') as f:
        f.write('test1.elf:     file format elf{}-littleriscv\n\n\n'.format(xlen))
        if vm_mode is not None:
            f.write('# translation: Sv{} (seed-selected)\n\n'.format(39 + 9 * vm_mode))
        f.write('Disassembly of section .text:\n\n00000000 <main>:\n')
        address = 0
        for w in words:
            digits = len(w[0]) // 4
            text = '{:0{}x}'.format(int(w[0], 2), digits) if digits <= 8 else '....'
            f.write('{:x}:\t\t{}\t{}\n'.format(address, text, w[1]))
            address += len(w[0]) // 8
    with open(os.path.join(out_dir, 'hex1.v'), 'w') as f:
        f.write('@00000000\n')
        for i in range(nwords):
            if i % 4 == 0 and i != 0:
                f.write('\n')
            f.write(' '.join('{:02x}'.format(b) for b in image[4 * i:4 * i + 4]) + ' ')
    with open(os.path.join(out_dir, 'program_info.txt'), 'w') as f:
        f.write('{}\n'.format(nwords))


def main():
    parser = argparse.ArgumentParser(description='Random RISC-V program generator')
    parser.add_argument('--xlen', type=int, choices=(32, 64), default=32)
    parser.add_argument('--count', type=int, default=300, help='body instructions')
    parser.add_argument('--seed', type=int, default=None)
    parser.add_argument('--no-interrupts', action='store_true', help='leave mie/mstatus.MIE clear')
    parser.add_argument('--no-fp', action='store_true', help='no floating-point instructions in the body')
    parser.add_argument('--out-dir', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Dump'))
    args = parser.parse_args()
    seed = args.seed if args.seed is not None else random.randrange(1 << 30)
    random.seed(seed)
    gen = Generator(args.xlen, args.count, not args.no_interrupts, not args.no_fp)
    gen.vm_mode = seed % 3
    words = gen.generate()
    if gen.p.size > VM_ROOT:
        raise SystemExit('program too large: {} bytes reach the page tables at 0x{:x}'.format(gen.p.size, VM_ROOT))
    write_outputs(words, args.out_dir, args.xlen, gen.vm_mode if args.xlen == 64 else None)
    print('xlen={} seed={} words={}{}'.format(args.xlen, seed, (gen.p.size + 3) // 4, ' vm=Sv{}'.format(39 + 9 * gen.vm_mode) if args.xlen == 64 else ''))


if __name__ == '__main__':
    main()

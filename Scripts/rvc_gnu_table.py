#!/usr/bin/env python3
"""Expansion of every compressed parcel as GNU binutils sees it: the disassembly of the parcel, assembled again without
compression. usage: rvc_gnu_table.py <32|64> <out file>. The output has 65536 hex words for $readmemh, indexed by the
parcel; an illegal parcel is 00000000 and a parcel with low bits 11 is xxxxxxxx."""
import os
import re
import subprocess
import sys
import tempfile

PREFIX = "riscv64-unknown-elf-"
RESERVED = (0x6101,)    # c.addi16sp with a zero immediate: the specification reserves it, the disassembler accepts it
xlen, out = sys.argv[1:]
march = ["-march=rv%sgc" % xlen, "-mabi=" + ("ilp32d" if xlen == "32" else "lp64d")]


def run(*cmd):
    return subprocess.run([PREFIX + cmd[0], *cmd[1:]], check=True, capture_output=True, text=True).stdout


def base(pc, op, args):
    """The base instruction of one disassembled parcel. The disassembler prints the HINT encodings under their compressed
    name, and c.mv as mv, which the assembler encodes as addi although c.mv expands to add."""
    a = args.split(",")
    if op in ("mv", "c.mv"):
        return f"add {a[0]},x0,{a[1]}"
    if op == "c.nop":
        return f"addi x0,x0,{a[0]}"
    if op == "c.li":
        return f"addi {a[0]},x0,{a[1]}"
    if op in ("c.slli", "c.srli", "c.srai", "c.add", "c.addi"):
        return f"{op[2:]} {a[0]},{a[0]},{a[1]}"
    if op == "c.lui":
        return f"lui {args}"
    if op in ("j", "jal", "beqz", "bnez"):
        return f"{op} {','.join(a[:-1] + ['.%+d' % (int(a[-1], 16) - pc)])}"
    return f"{op} {args}"


parcels = [v for v in range(65536) if v & 3 != 3]
with tempfile.TemporaryDirectory() as d:
    src, obj = os.path.join(d, "t.s"), os.path.join(d, "t.o")
    with open(src, "w") as f:
        f.write("".join(f".2byte {v}\n" for v in parcels))
    run("as", *march, src, "-o", obj)
    run("strip", obj)                                    # without the data mapping symbol the parcels count as code
    text = run("objdump", "-D", "-z", "-M", "numeric", "-j", ".text", obj)
    rows = re.findall(r"^ *([0-9a-f]+):\t([0-9a-f]+) *\t([\w.]+)(?:\t([^#\n]*?))?(?: *#.*| <.*)?$", text, re.M)
    if [int(r[1], 16) for r in rows] != parcels:
        sys.exit("rvc_gnu_table: the disassembly does not list every parcel once")
    legal = [r for r in rows if r[2] not in (".insn", "unimp") and int(r[1], 16) not in RESERVED
             and not (re.fullmatch(r"(c\.)?s[lr][la]i", r[2]) and int(r[3].split(",")[-1], 0) >= int(xlen))]
    with open(src, "w") as f:
        f.write(".option norvc\n.option norelax\n" +
                "".join(base(int(pc, 16), op, args) + "\n" for pc, _, op, args in legal))
    run("as", *march, src, "-o", obj)
    run("objcopy", "-O", "binary", "-j", ".text", obj, obj + ".bin")
    words = open(obj + ".bin", "rb").read()
if len(words) != 4 * len(legal):
    sys.exit("rvc_gnu_table: an instruction did not assemble to one 32-bit word")
table = ["xxxxxxxx" if v & 3 == 3 else "00000000" for v in range(65536)]
for i, r in enumerate(legal):
    table[int(r[1], 16)] = "%08x" % int.from_bytes(words[4 * i:4 * i + 4], "little")
with open(out, "w") as f:
    f.write("\n".join(table) + "\n")
print(f"rvc_gnu_table: {len(legal)} expanded, {len(parcels) - len(legal)} illegal")

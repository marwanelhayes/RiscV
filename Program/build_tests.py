# =============================================================================
# build_tests.py
# -----------------------------------------------------------------------------
# Builds the riscv-tests ISA programs and local directed tests for risc_top.
#
# The test sources, environment (env/p) and per-suite test lists (Makefrag)
# are used unmodified; only the link script differs (link.ld: code and data
# in the core's 128 KiB address space). Each test becomes one program directory:
#   binary1.txt       whole image, one 32-bit word per line ($readmemb)
#   dmem.hex          whole image, one XLEN-bit word per line ($readmemh)
#   program_info.txt  number of 32-bit words in the image
#   tohost.txt        address of the tohost symbol (hex)
#
# --soc builds the SoC directed tests instead (Verification/Soc/tests/*.S or DIR,
# link_soc.ld at 0x8000_0000, finisher-terminated; contract in Verification/Soc/README.md):
#   binary1.txt, program_info.txt, and uart.expect / uart.rx copied from <name>.expect / <name>.rx
#
# --image <bin> writes one program directory, <dir> itself, from a raw binary at 0x8000_0000 (a system
# image): binary1.txt, program_info.txt and image.hex (one XLEN-bit word per line, the +IMAGE file).
#
# Usage:
#   python3 build_tests.py --xlen 32 --out <dir> [--riscv-tests <path>]
#                          [--suites ui um ua uf ud uc mi si | --fence-i | --soc [DIR]]
# Prints one line per test: "<name> <dir>" when built, "SKIP <name> <reason>"
# when it does not link (too large for the memories).
# =============================================================================
import argparse
import glob
import hashlib
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, ".."))
COMPLIANCE = os.path.join(REPO, "Verification", "Core", "Compliance")   # link.ld and the directed .S tests
PREFIX = "riscv64-unknown-elf-"
MEM_BYTES = 131072                  # 2**FINAL_ADDR_WIDTH
SOC_TESTS = os.path.join(REPO, "Verification", "Soc", "tests")      # soc_test.h, link_soc.ld, *.S

SOC_DRAM_BYTES = 1 << 26            # 2**SOC_DRAM_LOG2


def write_words(path, image, word, fmt):
    """One little-endian <word>-byte word of image per line, formatted with fmt (032b: $readmemb, 08x: $readmemh)."""
    with open(path, "w") as f:
        for i in range(0, len(image), 1 << 16):
            chunk = image[i:i + (1 << 16)]
            f.write("".join(f"{int.from_bytes(chunk[j:j + word], 'little'):{fmt}}\n" for j in range(0, len(chunk), word)))


def suite_tests(isa_dir, suite):
    """Test names of one suite, from its Makefrag (<suite>_sc_tests)."""
    text = open(os.path.join(isa_dir, suite, "Makefrag")).read().replace("\\\n", " ")
    m = re.search(rf"^{suite}_sc_tests\s*=(.*)$", text, re.M)
    return m.group(1).split() if m else []


def build(isa_dir, env_dir, name, source, xlen, out_dir, virt=False, rvc=False):
    """Compile one test; return (dir, None) or (None, reason).
    virt: a -v test (virtual-memory env, linked with link_v.ld); env_dir is then the env tree copy.
    rvc: enable the C extension (the uc suite and c_fetch.S and core_straddle_irq.S); every other test stays rv{32,64}g."""
    ext = "c" if rvc else ""
    abi = "ilp32" if xlen == 32 else "lp64d"
    arch = [f"-march=rv{xlen}g{ext}", f"-mabi={abi}"]
    tdir = os.path.join(out_dir, name)
    os.makedirs(tdir, exist_ok=True)
    elf = os.path.join(tdir, name)
    flags = ["-static", "-mcmodel=medany", "-fvisibility=hidden", "-nostdlib", "-nostartfiles"]
    extra = []
    if virt:    # isa/Makefile:102 plus picolibc specs (no newlib headers) and a small page pool (LFSR_BITS)
        vdir = os.path.join(env_dir, "v")
        flags += ["--specs=picolibc.specs", "-DLFSR_BITS=4", "-std=gnu99", "-O2",
                  "-DENTROPY=0x" + hashlib.md5((name + "\n").encode()).hexdigest()[:7]]
        extra = [os.path.join(vdir, "entry.S"), *sorted(glob.glob(os.path.join(vdir, "*.c")))]
        env_dir = vdir
    cc = subprocess.run([PREFIX + "gcc", *arch, *flags, "-I" + env_dir,
                         "-I" + os.path.join(isa_dir, "macros", "scalar"),
                         "-T" + os.path.join(COMPLIANCE, "link_v.ld" if virt else "link.ld"),
                         *extra, source, "-o", elf],
                        capture_output=True, text=True)
    if cc.returncode != 0:
        why = re.search(r"(code|data) does not fit[^\n\"]*", cc.stderr)
        return None, why.group(0) if why else cc.stderr.strip().splitlines()[-1]

    subprocess.run([PREFIX + "objcopy", "-O", "binary", elf, elf + ".bin"], check=True)
    image = open(elf + ".bin", "rb").read()
    assert len(image) <= MEM_BYTES, name
    word = xlen // 8
    image += bytes(-len(image) % word)

    write_words(os.path.join(tdir, "binary1.txt"), image, 4, "032b")
    write_words(os.path.join(tdir, "dmem.hex"), image, word, f"0{2 * word}x")
    with open(os.path.join(tdir, "program_info.txt"), "w") as f:
        f.write(f"{len(image) // 4}\n")

    nm = subprocess.run([PREFIX + "nm", elf], capture_output=True, text=True, check=True).stdout
    tohost = re.search(r"^([0-9a-f]+) \w tohost$", nm, re.M)
    with open(os.path.join(tdir, "tohost.txt"), "w") as f:
        # -v: S-mode code stores through the kernel mapping (vm.c pa2kva: VA = PA - one megapage,
        # 4 MiB on Sv32, 2 MiB on Sv39), as an XLEN-bit address
        mega = (1 << 22) if xlen == 32 else (1 << 21)
        f.write(f"{(int(tohost.group(1), 16) - (mega if virt else 0)) % (1 << xlen):x}\n")
    return tdir, None


def build_soc(name, source, xlen, out_dir):
    """Compile one SoC directed test at 0x8000_0000; return (dir, None) or (None, reason)."""
    arch = ["-march=rv32g", "-mabi=ilp32"] if xlen == 32 else ["-march=rv64g", "-mabi=lp64d"]
    tdir = os.path.join(out_dir, name)
    os.makedirs(tdir, exist_ok=True)
    elf = os.path.join(tdir, name)
    cc = subprocess.run([PREFIX + "gcc", *arch, "-static", "-mcmodel=medany", "-nostdlib", "-nostartfiles",
                         "-I" + SOC_TESTS, "-I" + os.path.dirname(source), "-T" + os.path.join(SOC_TESTS, "link_soc.ld"),
                         source, "-o", elf], capture_output=True, text=True)
    if cc.returncode != 0:
        return None, cc.stderr.strip().splitlines()[-1]
    subprocess.run([PREFIX + "objcopy", "-O", "binary", elf, elf + ".bin"], check=True)
    image = open(elf + ".bin", "rb").read()
    image += bytes(-len(image) % 4)
    write_words(os.path.join(tdir, "binary1.txt"), image, 4, "032b")
    with open(os.path.join(tdir, "program_info.txt"), "w") as f:
        f.write(f"{len(image) // 4}\n")
    for ext, copy in ((".expect", "uart.expect"), (".rx", "uart.rx")):
        if os.path.exists(source[:-2] + ext):
            shutil.copyfile(source[:-2] + ext, os.path.join(tdir, copy))
    return tdir, None


def build_image(binary, xlen, out_dir):
    """A raw binary loaded at 0x8000_0000 (a system image) as a SoC program directory:
    binary1.txt and program_info.txt as build_soc, plus image.hex = the DRAM image for +IMAGE
    (one XLEN-bit little-endian word per line, $readmemh)."""
    image = open(binary, "rb").read()
    assert len(image) <= SOC_DRAM_BYTES, f"{binary}: {len(image)} bytes do not fit the {SOC_DRAM_BYTES}-byte DRAM"
    image += bytes(-len(image) % (xlen // 8))
    os.makedirs(out_dir, exist_ok=True)
    write_words(os.path.join(out_dir, "binary1.txt"), image, 4, "032b")
    write_words(os.path.join(out_dir, "image.hex"), image, xlen // 8, f"0{xlen // 4}x")
    with open(os.path.join(out_dir, "program_info.txt"), "w") as f:
        f.write(f"{len(image) // 4}\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--xlen", type=int, choices=(32, 64), required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--riscv-tests", default=os.environ.get("RISCV_TESTS", os.path.join(REPO, "ThirdParty", "riscv-tests")))
    selection = ap.add_mutually_exclusive_group()
    selection.add_argument("--suites", nargs="+", default=["ui", "um", "ua", "uf", "ud", "uc", "mi", "si"])
    selection.add_argument("--fence-i", action="store_true", help="build only the two FENCE.I tests")
    selection.add_argument("--soc", nargs="?", const=SOC_TESTS, help="build the SoC directed tests (*.S in DIR)")
    selection.add_argument("--image", help="raw binary loaded at 0x8000_0000: write it to --out as one SoC program directory")
    args = ap.parse_args()

    if args.image:
        build_image(args.image, args.xlen, args.out)
        return

    if args.soc:
        for source in sorted(glob.glob(os.path.join(args.soc, "*.S"))):
            name = os.path.basename(source)[:-2]
            tdir, why = build_soc(name, source, args.xlen, args.out)
            print(f"{name} {tdir}" if tdir else f"SKIP {name} {why}")
        return

    isa_dir = os.path.join(args.riscv_tests, "isa")
    env_dir = os.path.join(args.riscv_tests, "env", "p")
    if not os.path.isdir(env_dir):
        sys.exit(f"riscv-tests not found at {args.riscv_tests} "
                 "(git clone --recursive https://github.com/riscv-software-src/riscv-tests)")
    envs = args.riscv_tests + "/env"
    virt = not args.fence_i
    if virt:    # build from an env copy with RAM at 0 (rv*si-p-dirty and env/v/vm.c use DRAM_BASE)
        envs = os.path.join(args.out, "env")
        shutil.rmtree(envs, ignore_errors=True)
        shutil.copytree(os.path.join(args.riscv_tests, "env"), envs)
        enc = os.path.join(envs, "encoding.h")
        text = open(enc).read()
        assert "#define DRAM_BASE          0x80000000" in text
        open(enc, "w").write(text.replace("#define DRAM_BASE          0x80000000", "#define DRAM_BASE          0x0"))
        env_dir = os.path.join(envs, "p")
    tests = []
    for s in ["ui"] if args.fence_i else args.suites:
        suite = f"rv{args.xlen}{s}"
        names = ["fence_i"] if args.fence_i else suite_tests(isa_dir, suite)
        tests.extend((f"{suite}-p-{name}", os.path.join(isa_dir, suite, name + ".S")) for name in names)
        if virt and s in ("ui", "um", "ua", "uf", "ud", "uc"):
            tests.extend((f"{suite}-v-{name}", os.path.join(isa_dir, suite, name + ".S")) for name in names)
        if s == "ui":
            tests.append((f"{suite}-p-fence_i_smc", os.path.join(COMPLIANCE, "fence_i_smc.S")))
            tests.append((f"{suite}-p-c_fetch", os.path.join(COMPLIANCE, "c_fetch.S")))
            tests.append((f"{suite}-p-ma_split", os.path.join(COMPLIANCE, "ma_split.S")))
        if s == "mi":
            tests.append((f"{suite}-p-priv_u_mode", os.path.join(COMPLIANCE, "priv_u_mode.S")))
            tests.append((f"{suite}-p-priv_s_mode", os.path.join(COMPLIANCE, "priv_s_mode.S")))
            tests.append((f"{suite}-p-pa_fault", os.path.join(COMPLIANCE, "pa_fault.S")))
            tests.append((f"{suite}-p-priv_pmp", os.path.join(COMPLIANCE, "priv_pmp.S")))
            tests.append((f"{suite}-p-priv_vm", os.path.join(COMPLIANCE, "priv_vm.S")))
            tests.append((f"{suite}-p-priv_sstc", os.path.join(COMPLIANCE, "priv_sstc.S")))
            tests.append((f"{suite}-p-priv_counters", os.path.join(COMPLIANCE, "priv_counters.S")))
            tests.append((f"{suite}-p-f_state", os.path.join(COMPLIANCE, "f_state.S")))
            tests.append((f"{suite}-p-core_base_edges", os.path.join(COMPLIANCE, "core_base_edges.S")))
            tests.append((f"{suite}-p-core_reservation", os.path.join(COMPLIANCE, "core_reservation.S")))
            tests.append((f"{suite}-p-core_counters_edges", os.path.join(COMPLIANCE, "core_counters_edges.S")))
            tests.append((f"{suite}-p-core_priv_edges", os.path.join(COMPLIANCE, "core_priv_edges.S")))
            tests.append((f"{suite}-p-core_reset", os.path.join(COMPLIANCE, "core_reset.S")))
            tests.append((f"{suite}-p-core_straddle_irq", os.path.join(COMPLIANCE, "core_straddle_irq.S")))

    for name, source in tests:
        is_v = "-v-" in name
        is_c = name.startswith(f"rv{args.xlen}uc-") or name.endswith(("-p-c_fetch", "-p-core_straddle_irq"))
        tdir, why = build(isa_dir, envs if is_v else env_dir, name, source, args.xlen, args.out, is_v, is_c)
        if not tdir and name.endswith(("-p-fence_i", "-p-fence_i_smc")):
            sys.exit(f"{name}: {why}")
        print(f"{name} {tdir}" if tdir else f"SKIP {name} {why}")


if __name__ == "__main__":
    main()

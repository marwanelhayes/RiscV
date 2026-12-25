#!/usr/bin/env python3
"""Build the RISC-V architectural certification tests (ACT4) for riscv_soc.
usage: build_act.py --xlen <32|64> --out <dir> [--extensions I,M,...] [--jobs N]

The framework in ThirdParty/riscv-arch-test compiles each test, runs it on the Sail reference model and builds a
self-checking program with the results of Sail. This script writes the configuration of this core (from the example of a
core with the same device addresses), starts the framework and converts every program to <out>/bin/<test>.bin, a raw image
for 0x8000_0000 (Scripts/boot_soc.sh). A test ends with a write to the finisher: pass, or fail with code 1.
Tools, all under ThirdParty: the Buildroot GCC (out/br<xlen>), sail-riscv 0.16 (release binary), act-tools (Python environment, Ruby gems, bundle)."""
import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys

import yaml

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TP = os.environ.get("THIRD_PARTY", os.path.join(REPO, "ThirdParty"))
ACT = os.path.join(TP, "riscv-arch-test")
HAVE = "I M A F D C Zicsr Zifencei Zicntr Zmmul Zaamo Zalrsc Zca Zcd Zcf U S Sm Sv32 Sv39 Sv48 Sv57 Svbare Svade Sstc Ssu64xl Ssccptr Sstvecd".split()
# Programs that expect the other legal choice, for which the model has no setting:
# - RV32 Exceptions_F and Exceptions_Zc: a misaligned FLD raises the address-misaligned exception on this core.
# - Sv_ExceptionsZa*: a misaligned atomic on a page that also faults raises address-misaligned on this core, not the page fault.
ATOMIC = ("Sv_ExceptionsZaamoSm_sv{0}_exceptions_Zaamo_mprv_S_Mmode-00", "Sv_ExceptionsZaamo_sv{0}_exceptions_Zaamo_Smode-00",
          "Sv_ExceptionsZaamo_sv{0}_exceptions_Zaamo_Umode-00", "Sv_ExceptionsZalrscSm_sv{0}_exceptions_Zalrsc_mprv_S_Mmode-00",
          "Sv_ExceptionsZalrsc_sv{0}_exceptions_Zalrsc_Smode-00", "Sv_ExceptionsZalrsc_sv{0}_exceptions_Zalrsc_Umode-00")
DIFFERS = {"32": ("Exceptions_F-00", "Exceptions_Zc-00", *(t.format(32) for t in ATOMIC)), "64": tuple(t.format(39) for t in ATOMIC)}
SUITE = ("I,M,Zaamo,Zalrsc,F,D,Zca,Zcf,Zcd,Zicsr,Zifencei,"
         "Sm,S,U,Exceptions,InterruptsSm,InterruptsS,PMP,Sv,Svade,Svbare,Sstc,Ssccptr,Sstvecd,Ssu64xl,ZicsrF")

ap = argparse.ArgumentParser()
ap.add_argument("--xlen", choices=("32", "64"), required=True)
ap.add_argument("--out", required=True)
ap.add_argument("--extensions", default=SUITE)
ap.add_argument("--jobs", type=int, default=8)
a = ap.parse_args()
PREFIX = f"{TP}/out/br{a.xlen}/host/bin/riscv{a.xlen}-linux-"      # the framework needs GCC 15 or later
out = os.path.abspath(a.out)
name = f"riscv-soc-rv{a.xlen}"
cfg = os.path.join(out, "config")
src = os.path.join(ACT, "config", "cores", "cvw", f"cvw-rv{a.xlen}gc")
os.makedirs(cfg, exist_ok=True)


def read(f):
    return open(os.path.join(src, f)).read()


def write(f, text):
    path = os.path.join(cfg, f)
    if not os.path.exists(path) or open(path).read() != text:       # an equal file keeps its time: nothing is rebuilt
        open(path, "w").write(text)


def change(text, pattern, new):
    text, n = re.subn(pattern, new, text, flags=re.M | re.S)
    if n != 1:
        sys.exit(f"build_act: {n} places match {pattern!r}")
    return text


udb = yaml.safe_load(read(f"cvw-rv{a.xlen}gc.yaml"))
udb.update(name=name, description="riscv_soc of this project")
udb["implemented_extensions"] = [e for e in udb["implemented_extensions"] if e["name"] in HAVE]
for e in udb["implemented_extensions"]:
    if e["name"] in ("Sm", "S"):
        e["version"] = "= 1.13.0"
p = udb["params"]
for k in ("CACHE_BLOCK_SIZE", "FORCE_UPGRADE_CBO_INVAL_TO_FLUSH", "MUTABLE_MISA_B", "COUNTINHIBIT_EN", "HPM_EVENTS",
          *(f"HPM_COUNTER{n}_WIDTH" for n in range(3, 32))):
    p.pop(k, None)
p.update(MCOUNTENABLE_EN=[True] * 3 + [False] * 29, SCOUNTENABLE_EN=[True] * 3 + [False] * 29, HPM_COUNTER_EN=[False] * 32,
         MCOUNTINHIBIT_IMPLEMENTED=False, PMP_GRANULARITY=2, PMP_NA4_SUPPORTED=True, PHYS_ADDR_WIDTH=32,
         MTVEC_BASE_ALIGNMENT_VECTORED=4,
         MARCHID_IMPLEMENTED=False, MIMPID_IMPLEMENTED=False, VENDOR_ID_BANK=0, VENDOR_ID_OFFSET=0,
         MISALIGNED_LDST=True, MISALIGNED_LDST_EXCEPTION_PRIORITY="low", MISALIGNED_MAX_ATOMICITY_GRANULE_SIZE=4096,
         MISALIGNED_SPLIT_STRATEGY="custom", LRSC_MISALIGNED_BEHAVIOR="always raise access fault",
         LRSC_FAIL_ON_NON_EXACT_LRSC=True, M_MODE_ENDIANNESS="little", S_MODE_ENDIANNESS="little", U_MODE_ENDIANNESS="little")
p["MEDELEG_DELEGATABLE"][19] = True
for m in "MS":
    p[f"REPORT_VA_IN_{m}TVAL_ON_BREAKPOINT"] = p[f"REPORT_ENCODING_IN_{m}TVAL_ON_ILLEGAL_INSTRUCTION"] = False
for k in ("ARCH_ID_VALUE", "IMP_ID_VALUE"):
    p.pop(k)
write(f"{name}.yaml", yaml.safe_dump(udb, sort_keys=False))
write("test_config.yaml", f"""name: {name}
compiler_exe: {PREFIX}gcc
objdump_exe: {PREFIX}objdump
ref_model_exe: {TP}/sail-riscv/bin/sail_riscv_sim
udb_config: {name}.yaml
linker_script: link.ld
dut_include_dir: .
""")
write("link.ld", change(read("link.ld"), r"^RAM_LENGTH = \w+", "RAM_LENGTH = 0x4000000"))
sail = re.sub(r"(^|\s)//[^\n]*", r"\1", read("sail.json"))
sail = json.loads(re.sub(r",(\s*[}\]])", r"\1", sail))
for ext, d in sail["extensions"].items():
    if len(ext) > 1 and ext not in HAVE or ext in ("B", "H", "V"):
        d["supported"] = False
bits = {"len": 32, "value": "0x7"}
base, mem, plat = sail["base"], sail["memory"], sail["platform"]
base.update(writable_hpm_counters={"len": 32, "value": "0x0"}, mcounteren_writable_bits=bits, scounteren_writable_bits=bits)
base["privileged_isa_version"] = "Privileged_ISA_1_13"
base["mcountinhibit"]["supported"] = False
base["mtvec"]["vectored"]["base_alignment"] = 2
base["medeleg"]["delegatable_bits"]["value"] = "0x8B3FE"
base["mideleg"]["delegatable_bits"]["value"] = "0x222"
mem["pmp"].update(grain=0, na4_supported=True)
base["xtval_nonzero"].update(illegal_instruction=False, software_breakpoint=False)
mem["regions"][-1]["size"]["value"] = "0x4000000"
mem["misaligned"]["exceptions"] = {k: {"None": None} for k in ("load_store", "vector", "amo", "lrsc")}
for region in mem["regions"]:
    region["attributes"]["misaligned_exceptions"].update(amo="AccessFault", lrsc="AccessFault")
for region in mem["regions"][:-1]:
    region["attributes"]["misaligned_exceptions"]["load_store"] = {"Some": "AccessFault"}
plat.update(vendorid=0, archid=0, impid=0)
plat["reservation"]["require_exact_reservation_addr"] = True
write("sail.json", json.dumps(sail, indent=1))
halt = '#define RVMODEL_HALT_{0} \\\n  li x1, {1} ;\\\n  li t0, 0x00100000 ;\\\n  sw x1, 0(t0) ;\\\n  self_loop_{0}: ;\\\n    j self_loop_{0}\n'
macros = read("rvmodel_macros.h")
macros = change(macros, r"#define RVMODEL_HALT_PASS.*?j self_loop_pass[^\n]*\n", halt.format("PASS", "0x5555").replace("\\", r"\\"))
macros = change(macros, r"#define RVMODEL_HALT_FAIL.*?j self_loop_fail[^\n]*\n", halt.format("FAIL", "0x13333").replace("\\", r"\\"))
write("rvmodel_macros.h", macros)

env = dict(os.environ, UV_PROJECT_ENVIRONMENT=f"{TP}/act-tools/venv", UV_PYTHON="3.13", PYTHONDONTWRITEBYTECODE="1", ACT_OUT=out,
           PATH=f"{TP}/act-tools/bin:" + os.environ["PATH"])
work, tests = os.path.join(out, "work"), os.path.join(out, "tests")
shutil.rmtree(f"{out}/bin", ignore_errors=True)      # a failed build leaves no old program to run
if not os.path.isdir(tests) and subprocess.run(["uv", "run", "--frozen", "testgen", "testplans", "-o", tests, "--jobs", str(a.jobs),
                                               "--extensions", SUITE], cwd=ACT, env=env).returncode:
    sys.exit("build_act: the test generator failed")
shutil.copytree(os.path.join(ACT, "tests", "env"), os.path.join(tests, "env"), dirs_exist_ok=True)
if subprocess.run(["uv", "run", "--frozen", "act", os.path.join(cfg, "test_config.yaml"), "--workdir", work,
                   "--test-dir", tests, "--jobs", str(a.jobs), "--extensions", a.extensions], cwd=ACT, env=env).returncode:
    sys.exit("build_act: the framework failed")
elfs = sorted(glob.glob(f"{work}/{name}/elfs/**/*.elf", recursive=True))
os.makedirs(f"{out}/bin")
if a.extensions == SUITE and not {os.path.basename(e)[:-4] for e in elfs}.issuperset(DIFFERS[a.xlen]):
    sys.exit("build_act: DIFFERS names a program that does not exist")
for e in [e for e in elfs if os.path.basename(e)[:-4] not in DIFFERS[a.xlen]]:
    subprocess.run([PREFIX + "objcopy", "-O", "binary", e, f"{out}/bin/{os.path.basename(e)[:-4]}.bin"], check=True)
print(f"build_act: rv{a.xlen} {len(os.listdir(f'{out}/bin'))} programs, not run: {' '.join(DIFFERS[a.xlen]) or 'none'}")
sys.exit(not elfs)

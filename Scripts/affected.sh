#!/usr/bin/env bash
# Affected testbench tops of a change.
#
# Usage: Scripts/affected.sh <base tree> [<tree>]     (tree default ".")
#
# Compares Design/ Verification/ Scripts/ Program/ of the two trees and prints one line:
#   none              no change reaches a testbench top
#   full              the change affects every top (Scripts, Program, files.f, shared code)
#   tops: <t1> <t2>   sorted regress.sh tops (and soc_top) the change can reach
# A changed .sv/.svh/.v file reaches every file that mentions one of its declared names or its
# file name as a whole word, repeated to a fixpoint (over-approximation). The top list is read
# from the TOPS= line of regress.sh.
set -euo pipefail

exec python3 - "$1" "${2:-.}" <<'EOF'
import os, re, sys

base, tree = sys.argv[1], sys.argv[2]
DIRS = ("Design", "Verification", "Scripts", "Program")
SRC = (".sv", ".svh", ".v")
ID = r"[A-Za-z0-9_]"

# Every file of one tree, relative path -> absolute path.
def walk(root):
    out = {}
    for d in DIRS:
        for dp, _, fs in os.walk(os.path.join(root, d)):
            for f in fs:
                p = os.path.join(dp, f)
                out[os.path.relpath(p, root)] = p
    return out

def read(p):
    with open(p, "rb") as f:
        return f.read()

bf, tf = walk(base), walk(tree)
changed = sorted(r for r in set(bf) | set(tf)
                 if r not in bf or r not in tf or read(bf[r]) != read(tf[r]))

# Testbench tops: the TOPS= line of regress.sh, plus soc_top.
rs = os.path.join(tree, "Scripts/regress.sh")
if not os.path.exists(rs):
    rs = os.path.join(base, "Scripts/regress.sh")
tops = set(re.search(r'^TOPS="([^"]*)"', read(rs).decode(), re.M).group(1).split()) | {"soc_top"}

# Changes that affect every top.
FULL = ("Scripts/", "Program/", "Design/Common/", "Verification/Common/",
        "Verification/Protocol/", "Verification/Reference/")
if any(c.startswith(FULL) or os.path.basename(c) == "files.f" for c in changed):
    print("full"); sys.exit()

sel = set()
if any(c.startswith("Verification/Core/Compliance/") for c in changed): sel.add("risc_top")
if any(c.startswith("Verification/Soc/tests/") for c in changed): sel.add("soc_top")

# Source text per file (comments stripped): tree version, base version for deleted files.
def text(p):
    return re.sub(r"//[^\n]*", "", read(p).decode("utf-8", "replace"))

def srcs(files):
    return {r: p for r, p in files.items() if r.endswith(SRC) and r.startswith(("Design/", "Verification/"))}

DECL = re.compile(r"^[ \t]*(?:(?:virtual|extern|interface)[ \t]+)?(?:module|package|interface|program|class)"
                  r"[ \t]+(?:automatic[ \t]+|static[ \t]+)?(" + ID + "+)", re.M)
def declared(t):
    return set(DECL.findall(t))

# Name set and word set of every source file.
cur = srcs({**bf, **tf})
cur = {r: (tf.get(r) or bf[r]) for r in cur}
info = {}
for r, p in cur.items():
    t = text(p)
    words = set(re.findall(ID + "+", t)) | set(re.findall(ID + r"+\.(?:sv|svh|v)(?!" + ID + ")", t))
    info[r] = (words, declared(t), t)

# Seed names: both versions of every changed source file, plus the basename.
names, reached = set(), set()
for c in changed:
    if c in info or c.endswith(SRC) and c.startswith(("Design/", "Verification/")):
        names.add(os.path.basename(c))
        for files in (bf, tf):
            if c in files:
                names |= declared(text(files[c]))
        reached.add(c)

# A Verification/**/<t>.sv declaring module <t>, with <t> a top, is a top file: return <t>, else None.
def top_of(r):
    t = os.path.basename(r)[:-3]
    if r.startswith("Verification/") and r.endswith(".sv") and t in tops and r in info:
        if re.search(r"^[ \t]*module[ \t]+(?:automatic[ \t]+|static[ \t]+)?" + t + "(?!" + ID + ")", info[r][2], re.M):
            return t
    return None

# Fixpoint: a file that mentions a name adds its own names. Tops are roots: a reached top file
# adds no names (it is reached only for its top), since a mention of a top name is not a use.
grow = True
while grow:
    grow = False
    for r, (words, decl, _) in info.items():
        if r not in reached and words & names:
            reached.add(r)
            if top_of(r) is None:
                names |= decl | {os.path.basename(r)}
            grow = True

# A reached top file selects its top.
sel |= {top_of(r) for r in reached} - {None}

print("tops: " + " ".join(sorted(sel)) if sel else "none")
EOF

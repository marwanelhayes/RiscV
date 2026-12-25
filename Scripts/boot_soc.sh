#!/usr/bin/env bash
# =============================================================================
# boot_soc.sh
# -----------------------------------------------------------------------------
# System run of riscv_soc on a raw image loaded at 0x8000_0000 (firmware, kernel, ...), on Questa
# (soc_top bench, optional ISS + Spike lock-step) or Verilator (Verification/Soc/Verilator).
#
# Usage: Scripts/boot_soc.sh <questa|verilator> <image.bin> [--xlen 32|64] [--rx FILE] [--done STR]
#                            [--expect FILE]... [--cosim] [--max-cycles N] [--out DIR] [--seed N]
#   --xlen N         core XLEN (default 32; Verilator builds XLEN 32 and 64 into separate directories)
#   --rx FILE        UART RX bytes, injected raw once TX has printed "# " (+UART_RX), 20000 clocks apart
#   --done STR       end the run as a PASS when the UART output ends with STR (+UART_DONE)
#   --expect FILE    ordered-regex file the UART log must match (Program/check_expect.py); repeatable
#   --cosim          Questa only: ISS + Spike lock-step (default off: +NO_COSIM)
#   --max-cycles N   timeout in clocks, a FAIL (default 4000000000)
#   --out DIR        run directory (default ThirdParty/out/runs/<image name>)
#   --seed N         Questa: -sv_seed N; Verilator: +verilator+seed+N +verilator+rand+reset+2 (default 1 / none)
#
# Steps: 1. Program/build_tests.py --image into DIR/prog   2. the simulation, console in DIR/run.log, TX bytes in
# DIR/uart.log   3. Program/check_expect.py on uart.log. The last line is
#   BOOT_SOC PASS|FAIL <mode> cycles=<n> minstret=<n> wall=<s>s
# and the exit status is 0 only on PASS (the run's "SOC RESULT PASS" and every expect file matched).
# Questa needs the licence variables of regress.sh in the environment.
# =============================================================================
set -u

REPO=$(cd "$(dirname "$0")/.." && pwd)
usage() { sed -n '/^# Usage/,/^# Steps/p' "$0" | sed '$d'; exit 2; }

[ $# -ge 2 ] || usage
MODE=$1; IMAGE=$2; shift 2
[ "$MODE" = questa ] || [ "$MODE" = verilator ] || usage
[ -f "$IMAGE" ] || { echo "boot_soc.sh: no such image $IMAGE"; exit 2; }
IMAGE=$(realpath "$IMAGE")

XLEN=32; RX=""; DONE=""; COSIM=0; MAXC=4000000000; OUT=""; SEED=""; EXPECT=()
while [ $# -gt 0 ]; do
    [ "$1" = --cosim ] && { COSIM=1; shift; continue; }
    [ $# -ge 2 ] || usage
    case $1 in
        --xlen)       XLEN=$2 ;;
        --rx)         RX=$(realpath "$2") ;;
        --done)       DONE=$2 ;;
        --expect)     EXPECT+=("$(realpath "$2")") ;;
        --max-cycles) MAXC=$2 ;;
        --out)        OUT=$2 ;;
        --seed)       SEED=$2 ;;
        *)            usage ;;
    esac
    shift 2
done
[ -n "$OUT" ] || OUT=$REPO/ThirdParty/out/runs/$(basename "$IMAGE" .bin)
mkdir -p "$OUT" && OUT=$(cd "$OUT" && pwd) || exit 2
[ -z "$RX" ] || [ -f "$RX" ] || { echo "boot_soc.sh: no such RX file $RX"; exit 2; }

verdict() {   # verdict <PASS|FAIL> <cycles> <minstret>
    echo "BOOT_SOC $1 $MODE cycles=$2 minstret=$3 wall=$((SECONDS - T0))s"
    [ "$1" = PASS ]; exit
}
T0=$SECONDS

# 1. the image as a SoC program directory
python3 "$REPO/Program/build_tests.py" --image "$IMAGE" --xlen "$XLEN" --out "$OUT/prog" || verdict FAIL - -

# Plusargs shared by both simulators
PA=(+IMAGE="$OUT/prog/image.hex" +UART_LOG="$OUT/uart.log" +MAX_CYCLES="$MAXC")
[ -n "$RX" ] && PA+=(+UART_RX="$RX")
[ -n "$DONE" ] && PA+=("+UART_DONE=$DONE")

# 2. simulation
cd "$OUT" || exit 2
rc=0
if [ "$MODE" = questa ]; then
    # compiled and optimised exactly as regress.sh does for soc_top
    vsim -c -do "set XLEN $XLEN; do $REPO/Scripts/compile.do; quit -f" </dev/null > compile.log 2>&1
    if grep -v "(vdel-19)" compile.log | grep -qE "^(# )?\*\* Error|Errors: [1-9]"; then
        grep -m10 "Error" compile.log
        verdict FAIL - -
    fi
    vopt -64 +acc +floatparameters work.soc_top -o soc_top_opt </dev/null > vopt.log 2>&1 || { tail -5 vopt.log; verdict FAIL - -; }
    CO=(+NO_COSIM)
    if [ $COSIM = 1 ]; then
        SPIKE_LIB=$REPO/Verification/Reference/spike/libspike_dpi
        make -s -C "$(dirname "$SPIKE_LIB")" || verdict FAIL - -
        [ -f "$SPIKE_LIB.so" ] || { echo "boot_soc.sh: $SPIKE_LIB.so missing"; verdict FAIL - -; }
        CO=(-sv_lib "$SPIKE_LIB" +SPIKE)
    fi
    vsim -c -64 -gPROGRAM_DIR="$OUT/prog" "${CO[@]}" "${PA[@]}" soc_top_opt -sv_seed "${SEED:-1}" \
        +UVM_VERBOSITY=UVM_LOW +UVM_MAX_QUIT_COUNT=100 \
        -do "onfinish stop; run -all; quit -f" </dev/null > run.log 2>&1 || rc=$?
else
    export PATH=$HOME/tools/oss-cad-suite/bin:$PATH      # the Verilator the lint gate uses
    VDIR=$REPO/ThirdParty/out/vsoc$XLEN
    VBIN=$VDIR/vsoc
    VSRC=$REPO/Verification/Soc/Verilator
    mkdir -p "$VDIR"
    if [ ! -x "$VBIN" ] || [ -n "$(find "$REPO/Design" "$VSRC" -type f -newer "$VBIN" -print -quit)" ]; then
        (cd "$REPO" && verilator --cc --exe --build -j 4 -O3 -Wno-fatal --x-assign unique --x-initial unique --savable \
            -DXLEN="$XLEN" -F Design/files.f Verification/Soc/Verilator/soc_vtop.sv Verification/Soc/Verilator/soc_main.cpp \
            --top-module soc_vtop -Mdir "ThirdParty/out/vsoc$XLEN" -o vsoc) > verilator_build.log 2>&1 \
            || { tail -20 verilator_build.log; verdict FAIL - -; }
    fi
    VA=()
    [ -n "$SEED" ] && VA=(+verilator+seed+"$SEED" +verilator+rand+reset+2)
    "$VBIN" "${VA[@]}" "${PA[@]}" > run.log 2>&1 || rc=$?
fi

RES=$(grep -h "SOC RESULT" run.log | tail -1)
CYC=$(sed -n 's/.*cycles=\([0-9]*\).*/\1/p' <<< "$RES"); CYC=${CYC:--}
MI=$(sed -n 's/.*minstret=\([0-9]*\).*/\1/p' <<< "$RES"); MI=${MI:--}
[ "$MODE" = verilator ] && [ $rc -ne 0 ] && { tail -5 run.log; verdict FAIL "$CYC" "$MI"; }
case $RES in *"SOC RESULT PASS"*) ;; *) tail -5 run.log; verdict FAIL "$CYC" "$MI" ;; esac

# 3. the UART log must match every expect file, in order
if [ ${#EXPECT[@]} -gt 0 ]; then
    python3 "$REPO/Program/check_expect.py" "$OUT/uart.log" "${EXPECT[@]}" || verdict FAIL "$CYC" "$MI"
fi
verdict PASS "$CYC" "$MI"

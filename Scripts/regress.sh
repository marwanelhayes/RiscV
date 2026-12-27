#!/usr/bin/env bash
# =============================================================================
# regress.sh
# -----------------------------------------------------------------------------
# Headless regression: every testbench top x every XLEN x N random seeds,
# optionally compliance or directed FENCE.I programs on risc_top and the SoC
# directed tests on soc_top, then one PASS/FAIL
# table and the merged functional coverage. Exit status is 0 only if every run
# passes.
#
# Per XLEN the sources are compiled once (compile.do with XLEN set) and every
# top is optimised once (vopt); the simulations then only read the library, so
# up to JOBS of them run in parallel (each in its own directory). Per seed a fresh random program is generated
# with the same seed that drives -sv_seed, so a failing row is reproduced
# exactly with: regress.sh -x <xlen> -s <seed> -t <top>
#
# A run passes when it reaches the UVM report summary with 0 UVM_ERROR and
# 0 UVM_FATAL and hits no illegal coverage bin. Per XLEN, the UCDBs of all runs are merged into merged.ucdb and
# summarised in coverage.txt (one line per covergroup type).
#
# Layout of $WORK/x<xlen>:
#   run/            work library, logs/ (one log + UCDB per run), jobs/<run>/ (sim cwd)
#   prog/s<seed>/   program of each seed (fetch_top, risc_top)
#   compliance/     compliance program directories (-c or -f)
#   soc/            SoC directed test program directories (-S)
#   merged.ucdb     all runs merged; coverage.txt its per-covergroup summary
#
# Usage: Scripts/regress.sh [-n N] [-s "seed ..."] [-x "32 64"] [-t "top ..."] [-c|-f] [-S] [-E] [-P "n ..."] [-K "a:p ..."] [-A "pct ..."] [-C] | -V LOG
#   -n N     number of random seeds (default 3)
#   -s LIST  explicit seeds instead of random ones
#   -x LIST  XLEN values (default "32 64")
#   -t LIST  testbench tops (default: all sixteen; -t "" runs none)
#            ddr5_top is not in the default list: it needs the DDR5 controller RTL, or DDR5_MODEL=1 (bench model), to
#            elaborate. Its variables:
#              DDR5_TESTS     sequences to run (default all)
#              DDR5_CLOCKS    AXI_controller_APB clocks in MHz (default "400_400_100")
#              DDR5_ID_WIDTH  AXI ID width (default 4; 1 adds the row suffix .id1)
#              DDR5_MODEL=1   the bench model in place of the controller
#              DDR5_FAULTS    "<fault>:<test> ...": only these runs, the fault planted in the bench model, row suffix .f_<fault>
#            Rows: ddr5_top.<test>.k<clocks>.s<seed>[.id1][.f_<fault>]. FAIL_FAST has no effect when DDR5_FAULTS is set.
#   -c       also run the riscv-tests compliance suite (Program/build_tests.py)
#            (the -v- programs run Sv32 at XLEN 32, Sv39 at XLEN 64)
#   -f       run just the two FENCE.I tests from that suite
#   SOC_SEED: list of SoC seeds (default 1; a row name ends in .s<seed> when there is more than one).
#   SOC_ONLY: list of SoC programs to run (default all).
#   -S       also run the SoC directed tests (Verification/Soc/tests/*.S) on soc_top,
#            ISS + Spike lock-step at the virt map (contract: Verification/Soc/README.md)
#   -E       also run the RISC-V architectural certification tests (Program/build_act.py) on soc_top, ISS + Spike
#            lock-step. The programs stay in ACT_DIR (default ThirdParty/out/act), so only the first run builds them.
#   ACT_ONLY: glob of the certification programs to run, for example "M-*" (default all).
#   -P LIST  PCLK_DIV values (default "1"): every soc_top run is repeated per value with
#            -gPCLK_DIV=<n>, row name suffix .p<n>
#   -K LIST  bus_top clock pairs "<aclk_ns>:<pclk_ns>[:<clint_pclk_ns>]" (default: the bench default only): every
#            bus_top run is repeated per pair with +ACLK_NS=<a> +PCLK_NS=<p>, row name suffix .k<a>_<p>
#   mem_top (D-cache) and fetch_top (I-cache) also run once with a 4-way and once with a fully associative cache
#            (mem_top with 30 % AXI stalls), row name suffix .w<ways>
#   mem_top also runs once with mem_berr_test, where 20 % of the write-back responses are errors, row name suffix .berr
#   -A LIST  AXI stall percentages: risc_top is also run once per value with +AXI_STALL_PCT=<pct>, row name suffix .a<pct>
#   -C       also collect code coverage of the Design modules (statement, branch, condition, expression, FSM, toggle)
#            in the UCDBs; slower
#   -V LOG   print the verdict of an existing transcript (PASS, or FAIL and the first offending line) and exit
#   WORK     scratch directory (default <repo>/Scratch; deleted at the start of every run)
#   THIRD_PARTY  folder of the external suites and tools (default <repo>/ThirdParty)
#   JOBS     parallel simulations (default 12; each needs ~250 MB RAM)
#   MEM_MIN_MB  RAM guard (default 2048): a new simulation starts only when MemAvailable (capped by the
#            cgroup v2 memory.max - memory.current) is at least this many MB, or when none of this script runs
#   FAIL_FAST=1  stop at the first FAIL row: no further simulation starts, the running ones are killed,
#            `FAIL_FAST: stopped after <row name> FAIL` is printed, exit status 1 (2 for the mutant-mode
#            baseline). Unset or not 1: every run, every row.
#
# Mutant mode (only when MUT_V is set):
#   MUT_V=<netlist.v>  compile this netlist into library mutlib (work stays the RTL library,
#                      also mapped as rtllib); per top a config binds the instances listed
#                      in MUT_INST to mutlib, all others keep the RTL module
#   MUT_INST="<top>=<path>[,<path>...] ..."  per test top, the hierarchical instance paths
#                      (from the testbench top, e.g. bus_top.ClintBridge) bound to the netlist
#   MUTANTS="<k...>"   run the unmutated set first (+MUTSEL=0, must be all PASS,
#                      else exit 2), then one pool of (mutant, run) pairs, up to JOBS at once
#                      under the RAM guard, in three phases, each only for the mutants not
#                      yet caught: the first test top, the other non-compliance runs, the
#                      compliance runs.
#                      A failing run marks its mutant CAUGHT and its queued pairs are dropped.
#                      $WORK/x<xlen>/mutants.txt gets
#                      "<k> CAUGHT <run> <first error>" or "<k> SURVIVED".
#                      A run killed by the hang limit (3 x baseline time + 60 s) is not counted at once (a
#                      load-slowed correct run looks the same): at the end of each phase `TIMEOUT RECHECK <n> pairs`
#                      is printed and every such pair reruns alone, one at a time, with the same limit. Hung again:
#                      CAUGHT "TIMEOUT after <s> s (run hung, rechecked alone)"; error: CAUGHT with it; pass: no verdict.
#   MUT_TMO_PCT=<p>    (default 100) scales the first-attempt hang limit to <p> %, minimum 1 s; the recheck is unscaled
# =============================================================================
set -u

REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-$REPO/Scratch}
JOBS=${JOBS:-12}
export THIRD_PARTY=${THIRD_PARTY:-$REPO/ThirdParty}
MUT_V=${MUT_V:-}
MUT_INST=${MUT_INST:-}
MUTANTS=${MUTANTS:-}
RUNS=()
NSEEDS=3
SEEDS=""
XLENS="32 64"
TOPS="risc_top fetch_top decode_top execute_top mem_top writeback_top hazard_top csr_top flp_top tlb_top ptw_top pmp_top rvc_top clint_top plic_top uart_top bus_top rcc_top"
COMPLIANCE=0
FENCE_I=0
SOC=0
ACT=0
ACT_DIR=${ACT_DIR:-}
PDIVS="1"
KPAIRS=""
STALLS=""
CODECOV=0
CACHE_WAYS="4 32" # cache way counts mem_top and fetch_top also run: set associative, fully associative
COVOPT=()

# row_verdict <log>: PASS, or FAIL with the first illegal coverage bin hit, the UVM counts or the missing summary
row_verdict() {
    local errs fatals hit
    errs=$(sed -n 's/^# UVM_ERROR : *\([0-9]*\)$/\1/p' "$1" | tail -1)
    fatals=$(sed -n 's/^# UVM_FATAL : *\([0-9]*\)$/\1/p' "$1" | tail -1)
    hit=$(grep -m1 -e 'vsim-8565' -e '^# \*\* Error' -e '^# \*\* Fatal' "$1")
    if ! grep -q "UVM Report Summary" "$1"; then echo "FAIL no UVM report summary"
    elif [ "${errs:-1}" != 0 ] || [ "${fatals:-1}" != 0 ]; then echo "FAIL UVM_ERROR ${errs:-?} UVM_FATAL ${fatals:-?}"
    elif [ -n "$hit" ]; then echo "FAIL $hit"
    else echo PASS; fi
}

while getopts "n:s:x:t:cfCSEP:K:A:V:" opt; do
    case $opt in
        n) NSEEDS=$OPTARG ;;
        s) SEEDS=$OPTARG ;;
        x) XLENS=$OPTARG ;;
        t) TOPS=$OPTARG ;;
        c) COMPLIANCE=1 ;;
        f) FENCE_I=1 ;;
        S) SOC=1 ;;
        E) ACT=1 ;;
        C) CODECOV=1 ;;
        P) PDIVS=$OPTARG ;;
        K) KPAIRS=$OPTARG ;;
        A) STALLS=$OPTARG ;;
        V) row_verdict "$OPTARG"; exit ;;
        *) sed -n '/^# Usage/,/^# ===/p' "$0"; exit 2 ;;
    esac
done
if [ -z "$SEEDS" ]; then
    for _ in $(seq "$NSEEDS"); do SEEDS="$SEEDS $(( (RANDOM << 15 | RANDOM) % 1000000 ))"; done
fi

if [ $CODECOV = 1 ]; then
    mapfile -t COVOPT < <(grep -rhoE '^[[:space:]]*module[[:space:]]+[A-Za-z_0-9]+' "$REPO/Design" --include=*.sv | awk '{print "+cover=sbceft+" $2}' | sort -u)
fi

SPIKE_LIB=$REPO/Verification/Reference/spike/libspike_dpi   # built by Verification/Reference/spike/Makefile
ROWS=()        # result rows in print order: a row text, or @<file> a job writes
COVERAGE=()
FAILED=0
NOSPIKE=""     # " NOSPIKE" on a row that wanted Spike lock-step but ran ISS-only
SPIKE_WARN="WARN: $SPIKE_LIB.so missing: rows marked NOSPIKE ran ISS-only (build: make -C Verification/Reference/spike)"
[ -f "$SPIKE_LIB.so" ] || echo "$SPIKE_WARN"
[ -f "$SPIKE_LIB.so" ] && { make -s -C "$(dirname "$SPIKE_LIB")" || exit 1; }   # rebuild a stale reference

# run_one <xlen> <seed> <top> <name> [vsim args...]: one simulation of the
# optimised <top>_opt in jobs/<name>/ (own transcript), result row in logs/<name>.row
run_one() {
    local xlen=$1 seed=$2 top=$3 name=$4; shift 4
    local log=$PWD/logs/$name.log errs fatals cov status hit
    local t0=$SECONDS
    mkdir -p "jobs/$name" && ln -s ../../work "jobs/$name/work"
    (cd "jobs/$name" && ${MUT_TMO:+timeout $MUT_TMO} vsim -c -64 ${COVOPT[0]:+-coverage} ${MUT_V:+-L "$PWD/mutlib"} "$@" "${top}_opt" -sv_seed "$seed" \
        +UVM_VERBOSITY=UVM_LOW +UVM_MAX_QUIT_COUNT=${MUT_QUIT:-100} \
        -do "onfinish stop; run -all; coverage save ../../logs/$name.ucdb; coverage report -summary; quit -f" \
        </dev/null > "$log" 2>&1)
    [ -n "$MUT_V" ] && echo $((SECONDS - t0)) > "logs/$name.secs"

    errs=$(sed -n 's/^# UVM_ERROR : *\([0-9]*\)$/\1/p' "$log" | tail -1)
    fatals=$(sed -n 's/^# UVM_FATAL : *\([0-9]*\)$/\1/p' "$log" | tail -1)
    cov=$(awk '/Covergroups/ {print $NF; exit}' "$log")
    status=$(row_verdict "$log")
    hit=""
    [[ $status == *vsim-8565* ]] && hit=" illegal bin: ${status#FAIL }"
    printf '%-5s %-8s %-24s %-5s err=%-6s fatal=%-3s cov=%s%s%s\n' \
        "$xlen" "$seed" "$name" "${status%% *}" "${errs:-?}" "${fatals:-?}" "${cov:--}" "$NOSPIKE" "$hit" > "logs/$name.row"
}

# mem_free_mb: free RAM in MB, MemAvailable, capped by the cgroup v2 limit (memory.max - memory.current) when numeric
mem_free_mb() {
    local free cg max cur
    free=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
    cg=$(sed -n '1s/^0:://p' /proc/self/cgroup 2>/dev/null)
    if [ -n "$cg" ]; then
        max=$(cat "/sys/fs/cgroup$cg/memory.max" 2>/dev/null)
        cur=$(cat "/sys/fs/cgroup$cg/memory.current" 2>/dev/null)
        if [[ $max =~ ^[0-9]+$ && $cur =~ ^[0-9]+$ ]] && [ $(( (max - cur) / 1048576 )) -lt "$free" ]; then
            free=$(( (max - cur) / 1048576 ))
        fi
    fi
    echo "$free"
}

# wait_slot: return when a simulation may start: fewer than JOBS jobs running and
# at least MEM_MIN_MB free, or no job running at all (never deadlocks)
wait_slot() {
    local n
    while n=$(jobs -rp | wc -l); [ "$n" -gt 0 ]; do
        if [ "$n" -ge "$JOBS" ]; then
            wait -n
        elif [ "$(mem_free_mb)" -ge "${MEM_MIN_MB:-2048}" ]; then
            return
        else
            sleep 5
        fi
    done
}

# killtree <pid>: kill a process and all its descendants
killtree() {
    local c
    for c in $(pgrep -P "$1"); do killtree "$c"; done
    kill "$1" 2>/dev/null
}

# fail_fast: with FAIL_FAST=1 and a finished row FAIL: kill the running simulations, print the
# stop line, exit 1 (2 in mutant mode, where the unmutated baseline is the only row source)
fail_fast() {
    [ "${FAIL_FAST:-}" = 1 ] && [ -z "${DDR5_FAULTS:-}" ] || return 0
    local row f p
    for row in "${ROWS[@]}"; do
        [[ $row == @* ]] || continue
        f=${row#@}
        if [ -f "$f" ] && grep -q ' FAIL' "$f"; then
            for p in $(jobs -rp); do killtree "$p"; done
            wait 2>/dev/null
            echo "FAIL_FAST: stopped after $(basename "$f" .row) FAIL"
            [ -n "$MUT_V" ] && exit 2
            exit 1
        fi
    done
}

# launch <run_one args...>: run_one in the background, at most JOBS at a time, under the RAM guard
launch() {
    wait_slot
    fail_fast
    ROWS+=("@$PWD/logs/$4.row")
    run_one "$@" &
}

# queue <run_one args...>: collect the run in mutant mode, launch it otherwise
queue() {
    if [ -n "$MUT_V" ]; then
        RUNS+=("$1|$2|$3|$4|$NOSPIKE|${*:5}")
    else
        launch "$@"
    fi
}

# Compliance runs (riscv-tests, names rv*) form the last pool phase
COMP_RE='\|rv(32|64)[a-z]+-[pv]-'

# mutant_out <k>: verdict file of mutant k
mutant_out() { echo "$WORK/x${RUNS[0]%%|*}/mutants.$k.txt"; }

# pool_pair <k> <spec>: run of one (mutant, run) pair; a non-PASS row marks mutant k
# CAUGHT in $WORK/x<xlen>/mutants.<k>.txt (the first failure to finish wins)
pool_pair() {
    local k=$1 xlen seed top name nos rest row log err
    local MUT_QUIT=1
    local out; out=$(mutant_out)
    IFS='|' read -r xlen seed top name nos rest <<< "$2"
    cd "$WORK/x$xlen/run" || exit 1
    NOSPIKE=$nos
    # a mutant can hang a run: limit it to 3x the unmutated run's time + 60 s; the first attempt
    # is scaled by MUT_TMO_PCT, the recheck ($3 set) never
    local MUT_TMO=$(( 3 * $(cat "logs/$name.secs" 2>/dev/null || echo 600) + 60 ))
    [ -n "${3:-}" ] || MUT_TMO=$(( MUT_TMO * ${MUT_TMO_PCT:-100} / 100 ))
    [ "$MUT_TMO" -ge 1 ] || MUT_TMO=1
    run_one "$xlen" "$seed" "$top" "mut$k.$name" $rest "+MUTSEL=$k"
    row=$PWD/logs/mut$k.$name.row
    if ! grep -q ' PASS' "$row"; then
        log=$PWD/logs/mut$k.$name.log
        err=$(grep -m1 -E 'UVM_(ERROR|FATAL)' "$log" || true)
        if ! grep -q "UVM Report Summary" "$log" && [ -z "$err" ]; then
            [ -n "${3:-}" ] || { echo "$k|$2" >> "$WORK/recheck.txt"; return 0; }   # hang limit: rerun alone
            err="TIMEOUT after ${MUT_TMO} s (run hung, rechecked alone)"
        fi
        set -o noclobber                                   # O_EXCL: an existing verdict stays
        { echo "$k CAUGHT $name ${err:--}" > "$out"; } 2>/dev/null
    fi
    return 0
}

# run_pool <0|1|2>: the pairs of every mutant not yet caught, mutant-major in MUTANTS
# order, 0 = runs of the first test top, 2 = compliance runs, 1 = all others; up to JOBS
# at once under the RAM guard; the queued pairs of a caught mutant are dropped
run_pool() {
    local k spec c first
    first=$(cut -d'|' -f3 <<< "${RUNS[0]}")
    for k in $MUTANTS; do
        for spec in "${RUNS[@]}"; do
            if [[ $spec =~ $COMP_RE ]]; then c=2
            elif [ "$(cut -d'|' -f3 <<< "$spec")" = "$first" ]; then c=0
            else c=1; fi
            [ "$c" = "$1" ] || continue
            [ -f "$(mutant_out)" ] && break
            wait_slot
            [ -f "$(mutant_out)" ] && break
            pool_pair "$k" "$spec" &
        done
    done
    wait
    if [ -s "$WORK/recheck.txt" ]; then
        echo "TIMEOUT RECHECK $(wc -l < "$WORK/recheck.txt") pairs"
        while IFS='|' read -r k spec; do
            [ -f "$(mutant_out)" ] || ( pool_pair "$k" "$spec" recheck )
        done < "$WORK/recheck.txt"
        rm -f "$WORK/recheck.txt"
    fi
}

# vopt_tops <top...>: optimise each top once (+acc; PROGRAM_DIR left
# overridable with -g at vsim time). Mutant mode: optimise the config of the top,
# which binds the netlist to the instances of MUT_INST.
vopt_tops() {
    local top e paths p src gopt
    for top in "$@"; do
        src=work.$top
        gopt=()
        [[ $top == *_top_w* ]] && src=work.${top%_w*} && gopt=(-gWAY="${top##*_w}")   # cache shape
        [ "$top" = ddr5_top ] && gopt=(-timescale 1ns/1ps -GID_WIDTH="${DDR5_ID_WIDTH:-4}" -GBENCH_MODEL="${DDR5_MODEL:-0}")
        if [ -n "$MUT_V" ]; then
            src=""
            paths=""
            for e in $MUT_INST; do [ "${e%%=*}" = "$top" ] && paths=${e#*=}; done
            if [ -z "$paths" ]; then
                echo "regress.sh: no MUT_INST paths for $top" > "logs/vopt_$top.log"
            else
                {
                    echo "config ${top}_mcfg;"
                    echo "    design work.$top;"
                    echo "    default liblist work;"
                    for p in ${paths//,/ }; do echo "    instance $p liblist mutlib work;"; done
                    echo "endconfig"
                } > "logs/mcfg_$top.sv"
                if vlog -sv -work work "logs/mcfg_$top.sv" > "logs/vopt_$top.log" 2>&1; then
                    src=work.${top}_mcfg
                fi
            fi
        fi
        [ -n "$src" ] && vopt -64 +acc +floatparameters "${gopt[@]}" "${COVOPT[@]}" "$src" ${MUT_V:+-L mutlib} -o "${top}_opt" </dev/null > "logs/vopt_$top.log" 2>&1 ||
            { ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "vopt $top" "FAIL" "see $PWD/logs/vopt_$top.log")"); FAILED=1; }
    done
}

if [[ " $TOPS " == *" ddr5_trace_top "* ]]; then
    echo "regress.sh: ddr5_trace_top plays one trace per run (+TRACE=<name> +KIND=clean|bad) and is not a regression top" >&2
    exit 2
fi

# ddr5_queue <xlen> <seed>: one run per test (or fault:test pair of DDR5_FAULTS) and clock set of ddr5_top
ddr5_queue() {
    local xlen=$1 seed=$2 pair k test fault name id=""
    local tests=${DDR5_TESTS:-all}
    [ "${DDR5_ID_WIDTH:-4}" = 1 ] && id=.id1
    [ "$tests" = all ] && tests=$(grep -oE '^ *"[a-z0-9_]+_vseq":' "$REPO/Verification/Ddr5/ddr5_test_pkg.sv" | tr -d ' ":')
    local pairs=()
    if [ -n "${DDR5_FAULTS:-}" ]; then
        for pair in $DDR5_FAULTS; do pairs+=("$pair"); done
    else
        for test in $tests; do pairs+=(":$test"); done
    fi
    for pair in "${pairs[@]}"; do
        fault=${pair%%:*} test=${pair#*:}
        for k in ${DDR5_CLOCKS:-400_400_100}; do
            name=ddr5_top.$test.k$k.s$seed$id${fault:+.f_$fault}
            echo "[XLEN=$xlen seed=$seed] $name"
            queue "$xlen" "$seed" ddr5_top "$name" +DDR5_TEST="$test" +CLOCKS="$k" ${fault:+"+DDR5_FAULT=$fault"}
        done
    done
}

# Every run starts from an empty scratch area: no stale library, program or UCDB
rm -rf "${WORK:?}"
for xlen in $XLENS; do
    S=$WORK/x$xlen
    mkdir -p "$S/run/logs" "$S/prog"
    cd "$S/run" || exit 1

    echo "[XLEN=$xlen] compiling..."
    vsim -c -do "set XLEN $xlen; do $REPO/Scripts/compile.do; quit -f" </dev/null > logs/compile.log 2>&1
    if grep -v "(vdel-19)" logs/compile.log | grep -qE "^(# )?\*\* Error|Errors: [1-9]"; then
        grep -m10 "Error" logs/compile.log
        ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "compile" "FAIL" "see $S/run/logs/compile.log")")
        FAILED=1
        continue
    fi
    if [ -n "$MUT_V" ]; then
        echo "[XLEN=$xlen] compiling mutant netlist..."
        vmap rtllib "$S/run/work" > logs/vlog_mut.log 2>&1 && vlib mutlib >> logs/vlog_mut.log 2>&1 &&
            vlog -sv -work mutlib -L rtllib +define+XLEN=$xlen "$MUT_V" >> logs/vlog_mut.log 2>&1
        if [ $? != 0 ]; then
            grep -m10 -i error logs/vlog_mut.log
            ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "vlog mutant" "FAIL" "see $S/run/logs/vlog_mut.log")")
            FAILED=1
            continue
        fi
    fi
    vtops=$TOPS
    [ $COMPLIANCE = 1 ] || [ $FENCE_I = 1 ] && [[ " $TOPS " != *" risc_top "* ]] && vtops="$vtops risc_top"
    [ $SOC = 1 ] || [ $ACT = 1 ] && vtops="$vtops soc_top"
    shapes=""
    [ -z "$MUT_V" ] && shapes=$CACHE_WAYS
    for top in mem_top fetch_top; do
        [[ " $TOPS " == *" $top "* ]] && for w in $shapes; do vtops="$vtops ${top}_w$w"; done
    done
    vopt_tops $vtops

    # ── Random programs and unit environments ───────────────────────────────
    if [ -n "$TOPS" ]; then
        for seed in $SEEDS; do
            prog=$S/prog/s$seed; mkdir -p "$prog"
            python3 "$REPO/Program/riscv_testcase_generator.py" --xlen "$xlen" --seed "$seed" --out-dir "$prog" > /dev/null || exit 1
            for top in $TOPS; do
                extra=(); NOSPIKE=""
                [ "$top" = ddr5_top ] && { ddr5_queue "$xlen" "$seed"; continue; }
                case $top in
                    fetch_top) extra=(-gPROGRAM_DIR="$prog") ;;
                    rvc_top)   [ -f "$S/rvc_gnu.hex" ] || python3 "$REPO/Scripts/rvc_gnu_table.py" "$xlen" "$S/rvc_gnu.hex" || exit 1
                               extra=(+RVC_GNU="$S/rvc_gnu.hex") ;;
                    flp_top)   if [ -f "$THIRD_PARTY/berkeley-testfloat-3/COPYING.txt" ]; then   # independent vectors when the suite is there
                                   [ -f "$WORK/testfloat.txt" ] || bash "$REPO/Scripts/testfloat_vectors.sh" "$WORK/testfloat.txt" || exit 1
                                   extra=(+TESTFLOAT="$WORK/testfloat.txt")
                               fi ;;
                    risc_top)  extra=(-gPROGRAM_DIR="$prog")
                               if [ -f "$SPIKE_LIB.so" ]; then extra+=(-sv_lib "$SPIKE_LIB" +SPIKE)   # Spike lock-step next to the ISS
                               else NOSPIKE=" NOSPIKE"; fi ;;
                esac
                if [ "$top" = bus_top ] && [ -n "$KPAIRS" ]; then     # one run per ACLK:PCLK pair
                    for k in $KPAIRS; do                              # ACLK:PCLK[:CLINT PCLK]
                        IFS=: read -r ka kp kc <<< "$k"
                        echo "[XLEN=$xlen seed=$seed] $top $k"
                        queue "$xlen" "$seed" "$top" "$top.s$seed.k${ka}_${kp}${kc:+_c$kc}" "${extra[@]}" +ACLK_NS="$ka" +PCLK_NS="$kp" ${kc:+"+CLINT_PCLK_NS=$kc"}
                    done
                else
                    echo "[XLEN=$xlen seed=$seed] $top"
                    queue "$xlen" "$seed" "$top" "$top.s$seed" "${extra[@]}"
                    if [ "$top" = mem_top ] || [ "$top" = fetch_top ]; then
                        for w in $shapes; do                          # one more run per cache way count
                            echo "[XLEN=$xlen seed=$seed] $top ways $w"
                            queue "$xlen" "$seed" "${top}_w$w" "$top.s$seed.w$w" "${extra[@]}" +AXI_STALL_PCT=30
                        done
                    fi
                    if [ "$top" = mem_top ] && [ -z "$MUT_V" ]; then   # one more run with failing write-back responses
                        echo "[XLEN=$xlen seed=$seed] $top write-back errors"
                        queue "$xlen" "$seed" "$top" "$top.s$seed.berr" +UVM_TESTNAME=mem_berr_test +AXI_BRESP_ERR_PCT=20 +MEM_FENCEI
                    fi
                    if [ "$top" = risc_top ]; then
                        for a in $STALLS; do                          # one more run per AXI stall percentage
                            echo "[XLEN=$xlen seed=$seed] $top stall $a %"
                            queue "$xlen" "$seed" "$top" "$top.s$seed.a$a" "${extra[@]}" +AXI_STALL_PCT="$a"
                        done
                    fi
                fi
            done
        done
    fi

    # ── Compliance programs on risc_top (SV ISS lock-step) ────────────────────
    if [ $COMPLIANCE = 1 ] || [ $FENCE_I = 1 ]; then
        selection=()
        [ $COMPLIANCE = 0 ] && selection=(--fence-i)
        echo "[XLEN=$xlen] building compliance programs..."
        if ! python3 "$REPO/Program/build_tests.py" --xlen "$xlen" --out "$S/compliance" "${selection[@]}" > logs/compliance_build.log 2>&1; then
            tail -3 logs/compliance_build.log
            ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "compliance build" "FAIL" "see $S/run/logs/compliance_build.log")")
            FAILED=1
        fi
        while read -r name rest; do
            if [ "$name" = SKIP ]; then
                ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "${rest%% *}" "SKIP" "${rest#* }")")
                continue
            fi
            echo "[XLEN=$xlen] $name"
            # Spike only on the directed privilege tests: riscv-tests use F loads/stores the ISS does not model
            extra=(); NOSPIKE=""
            if [[ $name == *priv_u_mode || $name == *priv_s_mode || $name == *pa_fault || $name == *priv_pmp || $name == *priv_vm || $name == *priv_sstc || $name == *priv_counters || $name == *core_base_edges || $name == *core_reservation || $name == *core_counters_edges || $name == *core_priv_edges ]]; then
                [ -f "$SPIKE_LIB.so" ] && extra=(-sv_lib "$SPIKE_LIB" +SPIKE) || NOSPIKE=" NOSPIKE"
            fi
            queue "$xlen" 1 risc_top "$name" -gPROGRAM_DIR="$rest" +UVM_TESTNAME=risc_compliance_test "${extra[@]}"
        done < <(grep -E '^(SKIP )?rv[0-9]+' logs/compliance_build.log)
    fi

    # ── SoC directed tests on soc_top (ISS + Spike lock-step at the virt map) ──
    if [ $SOC = 1 ]; then
        echo "[XLEN=$xlen] building SoC tests..."
        if ! python3 "$REPO/Program/build_tests.py" --xlen "$xlen" --soc --out "$S/soc" > logs/soc_build.log 2>&1; then
            tail -3 logs/soc_build.log
            ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "soc build" "FAIL" "see $S/run/logs/soc_build.log")")
            FAILED=1
        fi
        while read -r name rest; do
            if [ "$name" = SKIP ]; then       # a SoC test that does not build is a failure
                ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "soc-${rest%% *}" "FAIL" "build: ${rest#* }")")
                continue
            fi
            [ -d "$rest" ] || continue
            [ -z "${SOC_ONLY:-}" ] || [[ " $SOC_ONLY " == *" $name "* ]] || continue
            extra=(); NOSPIKE=""
            [ -f "$SPIKE_LIB.so" ] && extra=(-sv_lib "$SPIKE_LIB" +SPIKE) || NOSPIKE=" NOSPIKE"
            [ -f "$rest/uart.rx" ] && extra+=(+UART_RX="$rest/uart.rx")
            tests=(soc_test)                                            # UVM tests that run this program
            case $name in
                soc_traffic)     tests=(soc_irq_test soc_overflow_test soc_reset_test soc_stall_test soc_mix_test) ;;
                soc_dram_error)  tests=(soc_error_test); extra+=(+NO_COSIM) ;;      # the ISS has no bus errors
                soc_finish_fail) tests=(soc_fail_test) ;;
                soc_trap_matrix) extra+=(+RTC_RATIO=100) ;;        # slow enough for two reads of one time value
            esac
            seeds=(${SOC_SEED:-1})
            for pdiv in $PDIVS; do                                      # one run per PCLK_DIV value, test and seed
                for test in "${tests[@]}"; do
                    for seed in "${seeds[@]}"; do
                        run=soc-$name.p$pdiv
                        [ ${#tests[@]} -gt 1 ] && run=soc-$name.${test:4:-5}.p$pdiv
                        [ ${#seeds[@]} -gt 1 ] && run=$run.s$seed
                        echo "[XLEN=$xlen] $run"
                        queue "$xlen" "$seed" soc_top "$run" -gPROGRAM_DIR="$rest" -gPCLK_DIV="$pdiv" "${extra[@]}" +UVM_TESTNAME="$test"
                    done
                done
            done
        done < logs/soc_build.log
    fi

    # ── Architectural certification tests on soc_top (self-checking with the results of the Sail model) ──
    if [ $ACT = 1 ]; then
        act=${ACT_DIR:-$THIRD_PARTY/out/act}/x$xlen
        echo "[XLEN=$xlen] building the architectural certification tests..."
        if ! python3 "$REPO/Program/build_act.py" --xlen "$xlen" --out "$act" > logs/act_build.log 2>&1; then
            tail -3 logs/act_build.log
            ROWS+=("$(printf '%-5s %-8s %-24s %-5s %s' "$xlen" "-" "act build" "FAIL" "see $S/run/logs/act_build.log")")
            FAILED=1
        fi
        for bin in "$act"/bin/${ACT_ONLY:-*}.bin; do
            [ -f "$bin" ] || continue
            name=$(basename "$bin" .bin)
            python3 "$REPO/Program/build_tests.py" --image "$bin" --xlen "$xlen" --out "$S/act/$name" || exit 1
            extra=(); NOSPIKE=""
            [ -f "$SPIKE_LIB.so" ] && extra=(-sv_lib "$SPIKE_LIB" +SPIKE) || NOSPIKE=" NOSPIKE"
            echo "[XLEN=$xlen] act-$name"
            queue "$xlen" 1 soc_top "act-$name" -gPROGRAM_DIR="$S/act/$name" "${extra[@]}" +IMAGE="$S/act/$name/image.hex" \
                +MAX_CYCLES=20000000 +DIRECTED="act_${name%%[-_]*}"
        done
    fi
done

# ── Mutant mode: unmutated baseline first, then the mutants ─────────────────
if [ -n "$MUT_V" ] && [ ${#RUNS[@]} -gt 0 ]; then
    for spec in "${RUNS[@]}"; do
        IFS='|' read -r xlen seed top name nos rest <<< "$spec"
        NOSPIKE=$nos
        launch "$xlen" "$seed" "$top" "$name" $rest +MUTSEL=0
    done
    wait
    fail_fast
    bad=0
    for row in "${ROWS[@]}"; do
        if [[ $row == @* ]] && grep -q ' FAIL' "${row#@}"; then
            cat "${row#@}"
            bad=1
        fi
    done
    if [ $bad != 0 ]; then
        echo "FAILURES in the unmutated baseline (+MUTSEL=0)"
        exit 2
    fi

    run_pool 0
    run_pool 1
    run_pool 2
    first=${RUNS[0]%%|*}
    for k in $MUTANTS; do [ -f "$(mutant_out)" ] || echo "$k SURVIVED" > "$(mutant_out)"; done
    for k in $MUTANTS; do cat "$WORK/x$first/mutants.$k.txt"; done > "$WORK/x$first/mutants.txt"
fi
wait
fail_fast

# ── Merged functional coverage of every run of each XLEN ────────────────────
for xlen in $XLENS; do
    S=$WORK/x$xlen
    cd "$S/run" 2>/dev/null || continue
    if [ -n "$MUT_V" ]; then
        mapfile -t ucdbs < <(ls logs/*.ucdb 2>/dev/null | grep -v '/mut' || true)
        if [ ${#ucdbs[@]} -gt 0 ]; then
            vcover merge -out "$S/merged.ucdb" "${ucdbs[@]}" > logs/merge.log 2>&1
            vcover report -cvg "$S/merged.ucdb" 2>/dev/null | awk -v x="$xlen" '
                /^=== Instance: / { inst = $3; sub(/^\//, "", inst); sub(/_pkg$/, "", inst) }
                /^ *Covergroups /  { printf "%-5s %-24s %s\n", x, inst, $NF }' > "$S/coverage.txt"
            while read -r line; do COVERAGE+=("$line"); done < "$S/coverage.txt"
        fi
    elif ls logs/*.ucdb > /dev/null 2>&1; then
        vcover merge -out "$S/merged.ucdb" logs/*.ucdb > logs/merge.log 2>&1
        vcover report -cvg "$S/merged.ucdb" 2>/dev/null | awk -v x="$xlen" '
            /^=== Instance: / { inst = $3; sub(/^\//, "", inst); sub(/_pkg$/, "", inst) }
            /^ *Covergroups /  { printf "%-5s %-24s %s\n", x, inst, $NF }' > "$S/coverage.txt"
        while read -r line; do COVERAGE+=("$line"); done < "$S/coverage.txt"
    fi
done

echo
printf '%-5s %-8s %-24s %-5s %s\n' XLEN SEED RUN RESULT DETAIL
for row in "${ROWS[@]}"; do
    if [[ $row == @* ]]; then
        [ -f "${row#@}" ] && cat "${row#@}" || echo "missing result: ${row#@}"
    else
        echo "$row"
    fi
done | tee "$WORK/results.txt"
grep -qE '^[0-9]+ +[^ ]+ +[^ ]+ +FAIL|^missing' "$WORK/results.txt" && FAILED=1
if [ ${#COVERAGE[@]} -gt 0 ]; then
    echo
    echo "Merged functional coverage (all runs of each XLEN: \$WORK/x<xlen>/merged.ucdb)"
    printf '%-5s %-24s %s\n' XLEN COVERGROUP COVERAGE
    printf '%s\n' "${COVERAGE[@]}"
fi
echo
[ -f "$SPIKE_LIB.so" ] || echo "$SPIKE_WARN"
[ $FAILED = 0 ] && echo "ALL PASS" || echo "FAILURES (logs in $WORK/x<xlen>/run/logs)"
exit $FAILED

#!/usr/bin/env bash
# Writes floating-point vectors of Berkeley TestFloat for flp_top (+TESTFLOAT=<file>).
# usage: testfloat_vectors.sh <out file>
# Source: ThirdParty/berkeley-softfloat-3 and ThirdParty/berkeley-testfloat-3 (github.com/ucb-bar), built here once with
# the RISCV specialization. Line: operation format mode A B C result flags. The numbers are those of fpu_operation_t,
# flp_t and round_mode_t; a single value is NaN-boxed and a 32-bit integer is sign-extended.
# The two- and three-operand sequences are long, so one line in a prime step is kept: all operations, formats and modes stay.
set -euo pipefail
T=${THIRD_PARTY:-$(cd "$(dirname "$0")/../ThirdParty" && pwd)}
B=build/Linux-x86_64-GCC
GEN=$T/berkeley-testfloat-3/$B/testfloat_gen
if [ ! -x "$GEN" ]; then
    make -s -C "$T/berkeley-softfloat-3/$B" SPECIALIZE_TYPE=RISCV
    make -s -C "$T/berkeley-testfloat-3/$B" SOFTFLOAT_DIR="$T/berkeley-softfloat-3" testfloat_gen
fi
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT

# vec <function> <mode number> <mode option> <operation> <format> <step> <shape>: shape is ff (all values floating point),
# if (integer operand), fi (integer result) or fma (the four fused operations in turn)
vec() {
    "$GEN" -tininessafter -exact "$3" "$1" | awk -v op="$4" -v fmt="$5" -v rm="$2" -v step="$6" -v shape="$7" '
        function wide(v, int32) {
            if (length(v) >= 16) return v
            if (length(v) == 1) return "000000000000000" v
            if (int32) return (v ~ /^[89A-F]/ ? "FFFFFFFF" : "00000000") v
            return "FFFFFFFF" v
        }
        function neg(v, h) { h = index("0123456789ABCDEF", substr(v, 1, 1)) - 1; return sprintf("%X", (h + 8) % 16) substr(v, 2) }
        NR % step == 0 {
            a = $1; b = c = "0000000000000000"; r = $(NF - 1); o = op
            if (NF > 3) b = $2
            if (NF > 4) c = $3
            if (shape == "fma") {                    # 21 a*b+c, 22 a*b-c, 23 -(a*b)+c, 24 -(a*b)-c
                o = 21 + n++ % 4
                if (o == 22 || o == 24) c = neg(c)
                if (o >= 23) a = neg(a)
            }
            print o, fmt, rm, wide(a, shape == "if"), wide(b), wide(c), wide(r, shape == "fi"), $NF
        }'
}

for m in "0 -rnear_even" "1 -rminMag" "2 -rmin" "3 -rmax" "4 -rnear_maxMag"; do
    for f in "f32 0" "f64 1"; do
        read -r rm opt t fmt <<< "$m $f"
        {
            vec ${t}_add "$rm" "$opt" 0 "$fmt" 47 ff
            vec ${t}_sub "$rm" "$opt" 1 "$fmt" 47 ff
            vec ${t}_mul "$rm" "$opt" 2 "$fmt" 23 ff
            vec ${t}_div "$rm" "$opt" 3 "$fmt" 47 ff
            vec ${t}_sqrt "$rm" "$opt" 4 "$fmt" 1 ff
            vec ${t}_mulAdd "$rm" "$opt" 21 "$fmt" 1499 fma
            vec ${t}_to_i32 "$rm" "$opt" 10 "$fmt" 1 fi
            vec ${t}_to_ui32 "$rm" "$opt" 11 "$fmt" 1 fi
            vec ${t}_to_i64 "$rm" "$opt" 25 "$fmt" 1 fi
            vec ${t}_to_ui64 "$rm" "$opt" 26 "$fmt" 1 fi
            vec i32_to_$t "$rm" "$opt" 17 "$fmt" 1 if
            vec ui32_to_$t "$rm" "$opt" 18 "$fmt" 1 if
            vec i64_to_$t "$rm" "$opt" 27 "$fmt" 1 if
            vec ui64_to_$t "$rm" "$opt" 28 "$fmt" 1 if
            if [ "$rm" = 0 ]; then
                vec ${t}_eq "$rm" "$opt" 13 "$fmt" 47 ff
                vec ${t}_lt "$rm" "$opt" 14 "$fmt" 47 ff
                vec ${t}_le "$rm" "$opt" 15 "$fmt" 47 ff
            fi
            if [ "$t" = f32 ]; then vec f32_to_f64 "$rm" "$opt" 30 1 1 ff
            else vec f64_to_f32 "$rm" "$opt" 29 0 1 ff; fi
        } > "$D/$rm$t" &
    done
done
wait
cat "$D"/* > "$1"
awk '{ k[$1 " " $2 " " $3]++ } END { for (i in k) c++; print "testfloat_vectors: " NR " vectors, " c " operation, format and mode groups"; exit c != 186 }' "$1"

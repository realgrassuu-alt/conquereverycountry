#!/bin/bash
# Runs tools/balance/pace.luau over many seeds, $JOBS at a time, and sums them up (pace_sum.luau).
#   tools/balance/pace_batch.sh <tag> <out dir> <seeds, e.g. "1-27"> [pace.luau options ...]
#   JOBS=8 tools/balance/pace_batch.sh now_pangaea build/pace/now 1-27 --root=build/pristine --cards=0
# One file per seed in <out dir> (<tag>_<seed>.txt); the summary line is printed and appended to
# <out dir>/summary.txt.
set -u
TAG="$1"; OUT="$2"; SEEDS="$3"; shift 3
JOBS="${JOBS:-8}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
A=${SEEDS%-*}; B=${SEEDS#*-}
export REPO OUT TAG
seq "$A" "$B" | xargs -P "$JOBS" -I{} bash -c 'cd "$REPO" && .bin/lune.exe run tools/balance/pace.luau -- --seed={} '"$*"' > "$OUT/${TAG}_{}.txt" 2>&1'
FILES=$(for s in $(seq "$A" "$B"); do echo "$OUT/${TAG}_$s.txt"; done)
cd "$REPO" && .bin/lune.exe run tools/balance/pace_sum.luau -- "$TAG" $FILES | tee -a "$OUT/summary.txt"

#!/usr/bin/env bash
# Short run of the real (paper-config) task to check it boots, measure VRAM and seconds/iteration.
#
#   bash bench.sh 64 2       # 1) does it start at all?
#   bash bench.sh 1024 10    # 2) mid-size
#   bash bench.sh 4096 20    # 3) the paper's num_envs; prints a projection for 30000 iterations
#
# Only --num_envs / --max_iterations are overridden; task and everything else are upstream defaults.
set -eo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/env.sh"
activate_env

N=${1:-64}
IT=${2:-2}
OUT="$WORK/bench"
mkdir -p "$OUT"
LOG="$OUT/bench_${N}envs_$(date +%m%d_%H%M%S).log"

nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits -l 2 > "$LOG.mem" &
MEM_PID=$!
trap 'kill $MEM_PID 2>/dev/null || true' EXIT

python "$SRC_DIR/InstinctLab/scripts/instinct_rl/train.py" \
    --task Instinct-Parkour-Target-Amp-G1-v0 \
    --num_envs "$N" --max_iterations "$IT" \
    --logroot "$OUT/runs" --headless 2>&1 | tee "$LOG"

echo
echo "================ bench summary ($N envs) ================"
PEAK=$(sort -n "$LOG.mem" | tail -1)
echo "peak GPU memory used: ${PEAK:-?} MiB"
# skip the first iteration (warm-up) when there is more than one
grep -oE 'Iteration time: [0-9.]+' "$LOG" | awk '{print $3}' | tail -n +2 | awk -v n="$N" '
    { s += $1; c++ }
    END {
        if (c == 0) { print "only one iteration finished; run with more iterations for a timing"; exit }
        m = s / c
        printf "mean iteration time (excluding first): %.2f s over %d iterations\n", m, c
        printf "projected 30000 iterations: %.1f hours\n", m * 30000 / 3600
    }'
echo "log: $LOG"

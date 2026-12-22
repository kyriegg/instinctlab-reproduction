#!/usr/bin/env bash
# Full paper-config run (task defaults: num_envs=4096, max_iterations=30000) inside tmux,
# so it keeps going if the SSH connection drops.
# The ONLY deviation from upstream defaults: checkpoints every 1000 iterations instead of 5000
# (agent.save_interval=1000; approved by the user 2026-09-20; does not change training itself).
#
#   bash train.sh          # start
#   tmux attach -t instinct_train      # watch (detach with Ctrl+b then d)
#
# Resume after an interruption (same log root; run folder name is the timestamp dir under $LOG_ROOT):
#   bash train.sh --resume --load_run 20260919_120000 --checkpoint model_5000.pt
#
# Any extra args are passed straight to train.py.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SESSION=instinct_train

if [ "$1" != "--inner" ]; then
    if tmux has-session -t "$SESSION" 2>/dev/null; then
        echo "tmux session '$SESSION' already exists: tmux attach -t $SESSION"
        exit 1
    fi
    ARGS=""
    [ $# -gt 0 ] && ARGS=$(printf '%q ' "$@")
    tmux new-session -d -s "$SESSION" "bash '$HERE/train.sh' --inner $ARGS; echo; echo '[train.sh] process exited, press Enter'; read"
    echo "started tmux session '$SESSION'. Watch it with: tmux attach -t $SESSION"
    exit 0
fi
shift  # drop --inner

# shellcheck disable=SC1091
source "$HERE/env.sh"
activate_env
mkdir -p "$LOG_ROOT"
python "$SRC_DIR/InstinctLab/scripts/instinct_rl/train.py" \
    --task Instinct-Parkour-Target-Amp-G1-v0 \
    --logroot "$LOG_ROOT" --headless agent.save_interval=1000 "$@" 2>&1 | tee -a "$LOG_ROOT/train_$(date +%m%d_%H%M%S).log"

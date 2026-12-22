#!/usr/bin/env bash
# Stop the paid instance shortly after training ends (finished OR crashed) so it stops billing.
# A shutdown keeps the data disk (AutoDL releases the instance only after 15 days shut down).
#
#   tmux new -d -s autoshutdown 'bash auto_shutdown.sh'      # start
#   tmux kill-session -t autoshutdown                        # cancel
#
# GRACE_MIN: minutes to wait after train.py exits, so the PC-side sync can still pull the last files.
# If train.py is running again during the grace period (e.g. you resumed), the countdown is dropped.
# DRY_RUN=1 logs everything but never calls shutdown.
GRACE_MIN=${GRACE_MIN:-60}
DRY_RUN=${DRY_RUN:-0}
TRAIN_PATTERN=${TRAIN_PATTERN:-"[s]cripts/instinct_rl/train.py"}   # [s] trick: does not match this script
LOG=${LOG:-/root/autodl-tmp/auto_shutdown.log}

log() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }
running() { pgrep -f "$TRAIN_PATTERN" >/dev/null; }

log "watching for '$TRAIN_PATTERN'; grace=${GRACE_MIN}min dry_run=$DRY_RUN"
while true; do
    while running; do sleep 60; done
    ended=$(date +%s)
    if ls /root/autodl-tmp/logs/*/model_30000.pt >/dev/null 2>&1; then
        log "train.py exited; model_30000.pt exists -> training FINISHED"
    else
        log "train.py exited and model_30000.pt does NOT exist -> crashed or stopped"
    fi
    resumed=0
    while [ $(( $(date +%s) - ended )) -lt $(( GRACE_MIN * 60 )) ]; do
        sleep 30
        if running; then resumed=1; break; fi
    done
    if [ "$resumed" = 1 ]; then log "train.py is running again, back to watching"; continue; fi
    break
done

log "grace period over, shutting down"
if [ "$DRY_RUN" = 1 ]; then log "dry run: not shutting down"; exit 0; fi
sync
shutdown

#!/usr/bin/env bash
# Shared settings for the Project Instinct server scripts. Source me: `source env.sh`.

# Work on the big data disk: AutoDL -> /root/autodl-tmp, RunPod -> /workspace, else $HOME.
# Override with `WORK=/some/path ./setup_server.sh`.
if [ -z "${WORK:-}" ]; then
    if   [ -d /root/autodl-tmp ]; then WORK=/root/autodl-tmp
    elif [ -d /workspace ];       then WORK=/workspace
    else                               WORK="$HOME"
    fi
fi
export WORK
export ENV_DIR="$WORK/instinct_env"
export SRC_DIR="$WORK/src"
export LOG_ROOT="$WORK/logs"

# Read by the patched AmassMotionCfg in g1_parkour_target_amp_cfg.py
export INSTINCT_MOTION_DIR="$WORK/data/parkour_motion_reference"

export OMNI_KIT_ACCEPT_EULA=YES
export ACCEPT_EULA=Y
# Never let a global user-site install shadow this env's isaaclab (bit us on the Windows laptop).
export PYTHONNOUSERSITE=1
unset PYTHONPATH

activate_env() {
    if [ -f "$ENV_DIR/bin/activate" ]; then
        # venv
        # shellcheck disable=SC1091
        source "$ENV_DIR/bin/activate"
    else
        # conda env created with -p. Non-login shells (tmux started over a non-interactive ssh) may not
        # have conda on PATH, so fall back to the usual install locations.
        local base=""
        if command -v conda >/dev/null 2>&1; then
            base="$(conda info --base)"
        else
            for base in /root/miniconda3 /opt/conda "$HOME/miniconda3" "$HOME/anaconda3"; do
                [ -f "$base/etc/profile.d/conda.sh" ] && break
            done
        fi
        # shellcheck disable=SC1091
        source "$base/etc/profile.d/conda.sh"
        conda activate "$ENV_DIR"
    fi
}

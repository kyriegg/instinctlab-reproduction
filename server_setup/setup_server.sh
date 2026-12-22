#!/usr/bin/env bash
# One-shot setup of the Project Instinct ("Hiking in the Wild") reproduction on a Linux GPU box.
# Pins the exact upstream commits used on the laptop. Safe to re-run: finished steps are skipped.
#
#   bash setup_server.sh
#
# Files expected next to this script: env.sh, instinctlab_required.patch, parkour_motion_reference.zip
set -eo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/env.sh"

ISAACLAB_URL=https://github.com/isaac-sim/IsaacLab.git
ISAACLAB_COMMIT=9be0de5f6196374fa793dc33978434542e7a40d3
INSTINCTLAB_URL=https://github.com/project-instinct/InstinctLab.git
INSTINCTLAB_COMMIT=74bca3e5a69f9d8b761789733ecb9c3b9009e87a
INSTINCT_RL_URL=https://github.com/project-instinct/instinct_rl.git
INSTINCT_RL_COMMIT=909a7aca170454b08d99bb98ff28f81c80bb9f99

echo "[setup] WORK=$WORK"
mkdir -p "$SRC_DIR" "$LOG_ROOT" "$WORK/data"

# ---- 1. system libraries (Isaac Sim wants GL/X libs even when headless). Best effort. ----
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"
$SUDO apt-get update -y >/dev/null 2>&1 || echo "[setup][warn] apt-get update failed, continuing"
$SUDO apt-get install -y git tmux unzip build-essential cmake \
    libglu1-mesa libgl1 libegl1 libxext6 libxrender1 libxt6 libsm6 \
    libxrandr2 libxi6 libxinerama1 libxcursor1 libvulkan1 python3.10-venv \
    || echo "[setup][warn] some apt packages failed to install, continuing"

# ---- 2. python 3.10 env (isaacsim 4.5 needs exactly 3.10) ----
if [ ! -d "$ENV_DIR" ]; then
    if command -v conda >/dev/null 2>&1; then
        conda create -y -p "$ENV_DIR" python=3.10
    elif command -v python3.10 >/dev/null 2>&1; then
        python3.10 -m venv "$ENV_DIR"
    else
        echo "[setup][ERROR] need conda or python3.10 on PATH" >&2
        exit 1
    fi
fi
activate_env
python -c "import sys; assert sys.version_info[:2] == (3, 10), sys.version" \
    || { echo "[setup][ERROR] env python is not 3.10" >&2; exit 1; }

# ---- 3. clone the three repos at the pinned commits ----
# AutoDL: /etc/network_turbo accelerates github. Only used for cloning; it breaks other hosts.
if [ -f /etc/network_turbo ]; then
    # shellcheck disable=SC1091
    source /etc/network_turbo || true
fi
clone_at() {
    local url=$1 dir=$2 commit=$3 extra=${4:-}
    # shellcheck disable=SC2086
    [ -d "$dir/.git" ] || git clone $extra "$url" "$dir"
    git -C "$dir" checkout -q "$commit"
}
# IsaacLab has a large history; a blobless clone only fetches the files of the pinned commit.
clone_at "$ISAACLAB_URL"    "$SRC_DIR/IsaacLab_instinct" "$ISAACLAB_COMMIT" "--filter=blob:none"
clone_at "$INSTINCTLAB_URL" "$SRC_DIR/InstinctLab"       "$INSTINCTLAB_COMMIT"
clone_at "$INSTINCT_RL_URL" "$SRC_DIR/instinct_rl"       "$INSTINCT_RL_COMMIT"
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY || true

# ---- 4. the only two source patches the run needs (data path + trimesh API) ----
cd "$SRC_DIR/InstinctLab"
if git apply --reverse --check "$HERE/instinctlab_required.patch" 2>/dev/null; then
    echo "[setup] InstinctLab patch already applied"
else
    git apply "$HERE/instinctlab_required.patch"
    echo "[setup] InstinctLab patch applied"
fi

# ---- 5. python packages (order follows the Isaac Lab 2.1 pip install guide) ----
# AutoDL's default pip.conf points at http://mirrors.aliyun.com. Aliyun throttles HTTP/1.1 (which is all
# pip speaks) to ~0.5MB/s and stalls on big wheels, while curl (HTTP/2) sees 11MB/s. Tsinghua's mirror is
# ~11MB/s over HTTP/1.1 too. Env var beats pip.conf. Skipped outside AutoDL.
if [ -f /etc/network_turbo ]; then
    export PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
fi

# Keep the few packages that unpinned dependencies (instinct_rl -> onnx, tensorboard -> protobuf, ...) would
# otherwise bump at the versions the laptop run was validated with.
export PIP_CONSTRAINT="$HERE/constraints.txt"

# pip that gives up on stalled downloads and retries (finished wheels stay in pip's cache, so retries resume).
pip_retry() {
    local n
    for n in 1 2 3 4 5; do
        timeout 1500 python -m pip install --default-timeout 30 --retries 10 "$@" && return 0
        echo "[setup][warn] pip attempt $n failed or stalled, retrying: $*"
        sleep 5
    done
    return 1
}

pip_retry --upgrade pip

# Same torch 2.5.1+cu118 wheels either way. On AutoDL (mainland China) download.pytorch.org is ~0.3MB/s
# and pip once hung silently on the mirror, so there the wheels are fetched with resumable curl from the
# Aliyun mirror. Force one path with TORCH_SRC=official|aliyun.
if [ -z "${TORCH_SRC:-}" ]; then
    if [ -f /etc/network_turbo ]; then TORCH_SRC=aliyun; else TORCH_SRC=official; fi
fi
if [ "$TORCH_SRC" = aliyun ]; then
    WHEEL_DIR="$WORK/wheels"; mkdir -p "$WHEEL_DIR"
    MIRROR=https://mirrors.aliyun.com/pytorch-wheels/cu118
    for f in "torch-2.5.1+cu118-cp310-cp310-linux_x86_64.whl" "torchvision-0.20.1+cu118-cp310-cp310-linux_x86_64.whl"; do
        for try in $(seq 1 60); do
            curl -sS -L -C - --connect-timeout 10 --speed-limit 200000 --speed-time 15                 -o "$WHEEL_DIR/$f" "$MIRROR/$f" && break
            echo "[setup][warn] download retry $try for $f"; sleep 2
        done
    done
    pip_retry "$WHEEL_DIR/torch-2.5.1+cu118-cp310-cp310-linux_x86_64.whl"               "$WHEEL_DIR/torchvision-0.20.1+cu118-cp310-cp310-linux_x86_64.whl"
else
    pip_retry torch==2.5.1 torchvision==0.20.1 --index-url https://download.pytorch.org/whl/cu118
fi
pip_retry "isaacsim[all,extscache]==4.5.0" --extra-index-url https://pypi.nvidia.com

# flatdict==4.0.1 (an isaaclab dependency) is sdist-only and its setup.py imports pkg_resources, which
# setuptools >= 81 no longer ships. Build it against an older setuptools, without build isolation.
pip_retry "setuptools<81" wheel
pip_retry --no-build-isolation flatdict==4.0.1

# Same as `isaaclab.sh --install none`: editable-install every source/* package, no RL frameworks.
for d in "$SRC_DIR"/IsaacLab_instinct/source/*/; do
    [ -f "$d/setup.py" ] && python -m pip install --editable "$d"
done
python -m pip install --editable "$SRC_DIR/instinct_rl"
python -m pip install --editable "$SRC_DIR/InstinctLab/source/instinctlab"

# Explicit re-pin in case an earlier step already left newer versions installed.
pip_retry onnx==1.16.1 protobuf==4.25.9 trimesh==5.1.0

# ---- 6. motion reference data ----
if [ ! -f "$INSTINCT_MOTION_DIR/parkour_motion_without_run.yaml" ]; then
    if [ -f "$HERE/parkour_motion_reference.zip" ]; then
        unzip -oq "$HERE/parkour_motion_reference.zip" -d "$WORK/data"
    else
        echo "[setup][warn] parkour_motion_reference.zip not found next to this script; training will fail until $INSTINCT_MOTION_DIR exists"
    fi
fi

# ---- 7. containers often lack the NVIDIA Vulkan ICD json; add it if the driver lib is present ----
# Headless containers (no X server): the GLX entry point returns NULL for vkCreateInstance
# (seen on AutoDL with drivers 535/580/595), while the EGL entry point works. Prefer EGL.
if [ ! -f /usr/share/vulkan/icd.d/nvidia_icd.json ] && [ ! -f /etc/vulkan/icd.d/nvidia_icd.json ]; then
    ICD_LIB=""
    if ldconfig -p | grep -q libEGL_nvidia.so.0; then ICD_LIB=libEGL_nvidia.so.0
    elif ldconfig -p | grep -q libGLX_nvidia.so.0; then ICD_LIB=libGLX_nvidia.so.0; fi
    if [ -n "$ICD_LIB" ]; then
        $SUDO mkdir -p /etc/vulkan/icd.d
        echo "{\"file_format_version\":\"1.0.0\",\"ICD\":{\"library_path\":\"$ICD_LIB\",\"api_version\":\"1.3.194\"}}" \
            | $SUDO tee /etc/vulkan/icd.d/nvidia_icd.json >/dev/null
        echo "[setup] wrote /etc/vulkan/icd.d/nvidia_icd.json ($ICD_LIB)"
    else
        echo "[setup][warn] no NVIDIA Vulkan ICD and no libEGL/libGLX_nvidia.so.0: Isaac Sim may fail to create a GPU device (see README)"
    fi
fi

echo "[setup] done. Running verify_env.sh ..."
bash "$HERE/verify_env.sh"

#!/usr/bin/env bash
# Sanity checks before spending GPU hours. Prints PASS/FAIL per item, exits 1 if anything failed.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/env.sh"
activate_env

echo "== GPU =="
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv || echo "FAIL: nvidia-smi"
echo "== RAM / disk =="
free -g | head -2
df -h "$WORK" | tail -1
echo "== Vulkan ICD =="
if [ -f /usr/share/vulkan/icd.d/nvidia_icd.json ] || [ -f /etc/vulkan/icd.d/nvidia_icd.json ]; then echo "PASS: nvidia_icd.json present"; else echo "WARN: no nvidia_icd.json"; fi

echo "== Python packages =="
python - <<'EOF'
import importlib.util, os, sys

work = os.environ["WORK"]
fail = False

def where(name):
    spec = importlib.util.find_spec(name)
    return spec.origin if spec and spec.origin else (list(spec.submodule_search_locations)[0] if spec else None)

# Each of these must resolve inside $WORK (i.e. this project's own clone / env), not somewhere else.
for name in ["isaaclab", "isaaclab_tasks", "isaaclab_assets", "instinctlab", "instinct_rl"]:
    p = where(name)
    ok = bool(p) and (p.startswith(work))
    fail |= not ok
    print(("PASS" if ok else "FAIL"), f"{name:16s} -> {p}")

import torch
print("torch", torch.__version__, "cuda", torch.version.cuda, "available:", torch.cuda.is_available())
fail |= not torch.cuda.is_available()

import trimesh
ok = hasattr(trimesh.Trimesh, "unique_faces")
fail |= not ok
print(("PASS" if ok else "FAIL"), "trimesh", trimesh.__version__, "has unique_faces")

import importlib.metadata as md
print("isaacsim", md.version("isaacsim"), "| isaaclab", md.version("isaaclab"))

d = os.environ["INSTINCT_MOTION_DIR"]
for f in ["parkour_motion_without_run.yaml", "parkour_motion_without_run_retargetted.npz"]:
    ok = os.path.isfile(os.path.join(d, f))
    fail |= not ok
    print(("PASS" if ok else "FAIL"), "motion file", os.path.join(d, f))

sys.exit(1 if fail else 0)
EOF
rc=$?
if [ $rc -eq 0 ]; then echo "== ALL CHECKS PASSED =="; else echo "== SOME CHECKS FAILED =="; fi
exit $rc

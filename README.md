# InstinctLab Reproduction — *Hiking in the Wild* (Project Instinct, G1 Parkour)

**English** | [中文](README_zh.md)

This repository documents a **faithful reproduction** of the official code of Project Instinct's *Hiking in the Wild*, [project-instinct/InstinctLab](https://github.com/project-instinct/InstinctLab).
The task is `Instinct-Parkour-Target-Amp-G1-v0`: Unitree G1, depth camera + proprioception, AMP-style rewards. It was trained from scratch on a single RTX 4090 with 4096 envs for 30000 iterations.

No hyperparameters were changed apart from the patches needed to run. The only training deviation is `save_interval=1000` (upstream default: 5000), which only affects how often checkpoints are saved.

## 1. Results at a glance

Final policy: `checkpoints/model_30000.pt`.

**Original training-terrain evaluation** (`eval/eval_full.py`, 4096 envs, 15000 steps, curriculum terrain): 61612 episodes, fall rate **1.9%**, mean terrain level 6.18 (6.03 at the end of training).

**Paper-protocol evaluation** (`eval/eval_paper.py`: 1000 robots per terrain type, pinned to the hardest level 9, curriculum disabled, 10000 steps):

| Terrain | This reproduction, episode success (%) | Paper Table I (%) |
|---|---|---|
| Rough (perlin_rough) | 99.95 | ≈100 |
| Gap (square_gaps) | 99.76 | ≈100 |
| Stair up | 99.99 | ≈100 |
| Platform up | 99.97 | ≈100 |
| Platform down | 99.42 | ≈100 |
| Stair down | 98.36 | ≈100 |
| Large Box | 95.85 | 100 |
| Small Box | 79.52 | 99.09 |
| Ramp | 84.49 | 100 |

Goal-reaching times are about 4.6–5.7 s, the same order as in the paper.
The paper does not define "success" or the evaluation difficulty, so protocol differences may explain part of the Box/Ramp gap.
The paper also mentions a post-training stage before deployment, which is not done here.
Detailed analysis (in Chinese): [`docs/README_2026-09-24_play与评估.md`](docs/README_2026-09-24_play与评估.md).

**Videos** (Play task, rendered locally on a laptop): `videos/model_3000_play_1env.mp4` (iteration 3000, visibly jittery) and `videos/model_30000_play_1env.mp4` (final model).

## 2. Versions

| Component | Version |
|---|---|
| IsaacLab | `isaac-sim/IsaacLab` @ `9be0de5` (isaaclab 0.38.0, i.e. the 2.1 series) |
| InstinctLab | `project-instinct/InstinctLab` @ `74bca3e` (release v1.0) |
| instinct_rl | `project-instinct/instinct_rl` @ `909a7ac` (release v1.0) |
| Isaac Sim | 4.5.0 |
| PyTorch | 2.5.1 |
| Training hardware | AutoDL RTX 4090 24 GB; 4096 envs ≈ 6.4 s/iter, peak VRAM 22.2 GB, 30000 iters ≈ 53 h |

## 3. Repository layout

| Path | Contents |
|---|---|
| `checkpoints/model_30000.pt` | Final policy (55 MB) |
| `training/agent.yaml`, `env.yaml` | The full configs actually used in training (auto-exported by instinct_rl) |
| `training/scalars.csv.gz` | All 118 TensorBoard scalars exported to CSV (the raw 270 MB tfevents file is too large and was not uploaded) |
| `training/train_0920_011629.log.gz` | Full training console log |
| `patches/` | Local changes relative to upstream (see Section 4) |
| `server_setup/` | One-shot Linux server setup: `setup_server.sh` / `verify_env.sh` / `bench.sh` / `train.sh`, plus the motion reference data `parkour_motion_reference.zip` |
| `run_instinct.ps1` | Windows laptop launcher that isolates the user site-packages (see Section 6) |
| `eval/` | `eval_full.py` (original terrain), `eval_paper.py` (paper protocol), `record_joints.py` (records joint trajectories), and results for checkpoints 3k / 15k / 30k |
| `videos/` | Play videos |
| `docs/` | Detailed work notes (Chinese) |
| `logs/` | Install, smoke-test and play logs |

## 4. Changes relative to upstream

Only two patches were used on the training server (`server_setup/instinctlab_required.patch`; the actual diffs at training time are in `patches/training_run_*.diff`):

1. `g1_parkour_target_amp_cfg.py`: the motion reference data path is read from the environment variable `INSTINCT_MOTION_DIR` instead of the hard-coded `~/Datasets`. The data is in `server_setup/parkour_motion_reference.zip`.
2. `terrains/terrain_importer.py`: `mesh.remove_duplicate_faces()` → `mesh.update_faces(mesh.unique_faces())`, because newer trimesh versions removed the old API.

Laptop only (`patches/IsaacLab_9be0de5_laptop_only.diff`, **do not use it on a server**):
- `app.vulkan` is disabled in `apps/isaaclab.python.headless.kit`, to work around the "Multiple ICDs" Vulkan conflict between the Intel iGPU and the NVIDIA dGPU.
- `asset_converter_base.py`: the hard-coded `/tmp/IsaacLab` is replaced with `tempfile.gettempdir()` so that it works on Windows.

## 5. How to reproduce

### Training (Linux server, 24 GB+ VRAM recommended)

```bash
cd server_setup
bash setup_server.sh      # install deps, clone the three repos at the pinned commits, apply patches, unpack data
bash verify_env.sh        # everything must PASS
bash bench.sh 4096 20     # measure VRAM and s/iter
bash train.sh             # start full training in tmux; this run additionally sets agent.save_interval=1000
```

Resume: `bash train.sh --resume --load_run <run_dir> --checkpoint model_N.pt`. See [`server_setup/README.md`](server_setup/README.md) (in Chinese) for details.

### Evaluation

Run the scripts in `eval/` from the InstinctLab repo root. `--load_run` is the absolute path of the directory that holds `model_30000.pt`.

```bash
# Paper protocol (3 terrain types per run, 3 runs in total; see eval/results_paper/)
python eval_paper.py --task=Instinct-Parkour-Target-Amp-G1-v0 --load_run=/abs/run --checkpoint=model_30000.pt \
    --terrains boxes mesh_boxes hf_pyramid_slope_inv --envs_per_terrain 1000 --steps 10000 --headless
# Original curriculum terrain
python eval_full.py --task=Instinct-Parkour-Target-Amp-G1-v0 --load_run=/abs/run --checkpoint=model_30000.pt \
    --num_envs 4096 --steps 15000 --headless
```

### Local play / video recording (Windows laptop, 8 GB VRAM)

The original 200-tile terrain runs out of memory on 8 GB of VRAM (the Warp BVH for the depth camera and height scanner does not fit), so only the Play task works:

```powershell
$env:VK_ICD_FILENAMES = "<NVIDIA nv-vk64.json in the DriverStore>"   # force NVIDIA Vulkan on hybrid-GPU laptops
.\run_instinct.ps1 InstinctLab\source\instinctlab\instinctlab\tasks\parkour\scripts\play.py `
  --task=Instinct-Parkour-Target-Amp-G1-Play-v0 --load_run=<abs path to run dir> `
  --checkpoint=model_30000.pt --num_envs=1 --headless --video --video_length=500
```

## 6. Pitfalls

- **User site-packages shadowing the right package.** On Windows, an editable IsaacLab installed in the user site-packages is imported before the conda env's copy, which gives `No module named 'omni.physics.tensors.api'`. Clearing `PYTHONPATH` is not enough; you need `PYTHONNOUSERSITE=1`, which is what `run_instinct.ps1` sets. In any new environment, check first with `python -c "import isaaclab; print(isaaclab.__file__)"`.
- **Running the original task on 8 GB VRAM freezes the whole machine.** The cause is not `num_envs` (it also happens with 10 envs). It is the raycast BVH of the 10×20 terrain grid. On Windows, the resulting D3D12 GPU page fault hangs the system and needs a hard reboot.
- **AutoDL containers cannot render.** Isaac Sim 4.5's RTX renderer segfaults in `librtx.scenedb.plugin.so` with drivers 535, 580 and 595, even on an empty scene with `--enable_cameras`. Headless training and evaluation are not affected. The Vulkan ICD must point to `libEGL_nvidia.so.0`, not `libGLX_nvidia.so.0`.
- **AutoDL's default pip mirror is very slow.** Switch to the Tsinghua mirror. `flatdict==4.0.1` needs `setuptools<81` + `--no-build-isolation`. instinct_rl's dependencies are not pinned, so `server_setup/constraints.txt` pins onnx and protobuf.

## 7. Acknowledgements and license

The code, patches and motion reference data come from, or are derived from, [project-instinct/InstinctLab](https://github.com/project-instinct/InstinctLab) and [project-instinct/instinct_rl](https://github.com/project-instinct/instinct_rl). They are released under **CC BY-NC 4.0** (see `LICENSE`), so non-commercial use only. Please cite the original paper, *Hiking in the Wild* (Project Instinct).

The policy trained here was later used as the teacher for DAgger distillation in [sonic-perception-student](https://github.com/kyriegg/sonic-perception-student).

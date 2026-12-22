# InstinctLab Reproduction — *Hiking in the Wild* (Project Instinct, G1 Parkour)

[English](README.md) | **中文**

本仓库是对 Project Instinct 论文 *Hiking in the Wild* 官方代码 [project-instinct/InstinctLab](https://github.com/project-instinct/InstinctLab) 的**原样复现**记录：
任务 `Instinct-Parkour-Target-Amp-G1-v0`（Unitree G1，深度相机 + 本体感知，AMP 风格奖励），4096 环境、30000 次迭代，在单张 RTX 4090 上从头训练。

除了运行必需的补丁外不改任何超参；唯一的训练偏差是 `save_interval=1000`（上游 5000），只影响存档频率。

> This is a faithful reproduction of the official InstinctLab parkour task. Final checkpoint, training curves, evaluation scripts/results, server setup scripts and patches are included.

## 1. 结果速览

最终策略 `checkpoints/model_30000.pt`：

**原版训练地形评估**（`eval/eval_full.py`，4096 环境，15000 步，curriculum 地形）：61612 个回合，摔倒率 **1.9%**，平均地形等级 6.18（训练结束时 6.03）。

**按论文协议评估**（`eval/eval_paper.py`：每种地形 1000 个机器人，固定在最高难度 level 9，关闭 curriculum，10000 步）：

| 地形 | 本复现 episode success (%) | 论文 Table I (%) |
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

到达目标时间约 4.6–5.7 s，与论文同量级。论文没有给出成功的定义和评估难度，协议差异可能是 Box/Ramp 差距的部分原因；论文还提到部署前做过后训练（post-training），本仓库没有做。详细分析见 [`docs/README_2026-09-24_play与评估.md`](docs/README_2026-09-24_play与评估.md)。

**视频**（Play 版任务，笔记本本地渲染）：`videos/model_3000_play_1env.mp4`（第 3000 次迭代，明显发抖）、`videos/model_30000_play_1env.mp4`（最终模型）。

## 2. 版本

| 组件 | 版本 |
|---|---|
| IsaacLab | `isaac-sim/IsaacLab` @ `9be0de5`（isaaclab 0.38.0，即 2.1 系列） |
| InstinctLab | `project-instinct/InstinctLab` @ `74bca3e`（release v1.0） |
| instinct_rl | `project-instinct/instinct_rl` @ `909a7ac`（release v1.0） |
| Isaac Sim | 4.5.0 |
| PyTorch | 2.5.1 |
| 训练硬件 | AutoDL RTX 4090 24GB，4096 envs ≈ 6.4 s/iter，峰值显存 22.2 GB，30000 iters ≈ 53 h |

## 3. 目录

| 路径 | 内容 |
|---|---|
| `checkpoints/model_30000.pt` | 最终策略（55 MB） |
| `training/agent.yaml`, `env.yaml` | 训练时实际使用的完整配置（instinct_rl 自动导出） |
| `training/scalars.csv.gz` | TensorBoard 全部 118 个标量导出成 CSV（原 tfevents 270 MB 太大，未上传） |
| `training/train_0920_011629.log.gz` | 完整训练终端日志 |
| `patches/` | 相对上游的本地改动（见第 4 节） |
| `server_setup/` | Linux 服务器一键部署：`setup_server.sh` / `verify_env.sh` / `bench.sh` / `train.sh`，动作参考数据 `parkour_motion_reference.zip` |
| `run_instinct.ps1` | Windows 笔记本启动脚本（隔离 user site-packages，见第 5 节） |
| `eval/` | `eval_full.py`（原版地形）、`eval_paper.py`（论文协议）、`record_joints.py`（录关节轨迹）及 3k/15k/30k 的结果 |
| `videos/` | play 视频 |
| `docs/` | 详细工作记录（中文） |
| `logs/` | 安装、smoke test、play 日志 |

## 4. 相对上游的改动

训练服务器上只用了两处补丁（`server_setup/instinctlab_required.patch`；训练时的实际 diff 见 `patches/training_run_*.diff`）：

1. `g1_parkour_target_amp_cfg.py`：动作参考数据路径从写死的 `~/Datasets` 改成读环境变量 `INSTINCT_MOTION_DIR`（数据见 `server_setup/parkour_motion_reference.zip`）。
2. `terrains/terrain_importer.py`：`mesh.remove_duplicate_faces()` → `mesh.update_faces(mesh.unique_faces())`（新版 trimesh 删除了旧 API）。

仅笔记本使用（`patches/IsaacLab_9be0de5_laptop_only.diff`，**服务器上不要用**）：
- `apps/isaaclab.python.headless.kit` 里把 `app.vulkan` 关掉，规避 Intel 核显 + NVIDIA 独显的 "Multiple ICDs" Vulkan 冲突；
- `asset_converter_base.py` 把写死的 `/tmp/IsaacLab` 换成 `tempfile.gettempdir()`（Windows 可移植性）。

## 5. 复现步骤

### 训练（Linux 服务器，推荐 24GB+ 显存）

```bash
cd server_setup
bash setup_server.sh      # 装依赖、克隆三个仓库并固定 commit、打补丁、解压数据
bash verify_env.sh        # 必须全部 PASS
bash bench.sh 4096 20     # 测显存和 s/iter
bash train.sh             # tmux 里启动完整训练；本复现额外加了 agent.save_interval=1000
```

断点续训：`bash train.sh --resume --load_run <run_dir> --checkpoint model_N.pt`。详见 [`server_setup/README.md`](server_setup/README.md)。

### 评估

把 `eval/*.py` 放进 InstinctLab 仓库根目录运行（`--load_run` 指向放 `model_30000.pt` 的目录的绝对路径）：

```bash
# 论文协议（每组 3 种地形，共 3 组，见 eval/results_paper/）
python eval_paper.py --task=Instinct-Parkour-Target-Amp-G1-v0 --load_run=/abs/run --checkpoint=model_30000.pt \
    --terrains boxes mesh_boxes hf_pyramid_slope_inv --envs_per_terrain 1000 --steps 10000 --headless
# 原版 curriculum 地形
python eval_full.py --task=Instinct-Parkour-Target-Amp-G1-v0 --load_run=/abs/run --checkpoint=model_30000.pt \
    --num_envs 4096 --steps 15000 --headless
```

### 本地 play / 录视频（Windows 笔记本，8GB 显存）

原版 200 块地形在 8GB 显存上会 OOM（深度相机 + 高度扫描的 Warp BVH），只能用 Play 版任务：

```powershell
$env:VK_ICD_FILENAMES = "<DriverStore 里 NVIDIA 的 nv-vk64.json>"   # 双显卡笔记本强制走 NVIDIA Vulkan
.\run_instinct.ps1 InstinctLab\source\instinctlab\instinctlab\tasks\parkour\scripts\play.py `
  --task=Instinct-Parkour-Target-Amp-G1-Play-v0 --load_run=<abs path to run dir> `
  --checkpoint=model_30000.pt --num_envs=1 --headless --video --video_length=500
```

## 6. 踩过的坑

- **user site-packages 抢包**：Windows 上如果用户目录的 site-packages 里装过别的 IsaacLab（editable），它会在 `sys.meta_path` 里抢在 conda 环境之前被导入，报 `No module named 'omni.physics.tensors.api'`。只清 `PYTHONPATH` 不够，必须 `PYTHONNOUSERSITE=1`（`run_instinct.ps1` 做的就是这个）。任何新环境先跑 `python -c "import isaaclab; print(isaaclab.__file__)"` 确认。
- **8GB 显存跑原版任务会把整台机器卡死**：不是 num_envs 的问题（10 个环境也会），而是 10×20 地形网格的 raycast BVH 太大；Windows 上 D3D12 GPU pagefault 会让系统挂死，只能硬重启。
- **AutoDL 容器无法渲染**：Isaac Sim 4.5 的 RTX 渲染器在 `librtx.scenedb.plugin.so` 段错误（试过驱动 535/580/595），连空场景 `--enable_cameras` 都崩；无渲染训练/评估不受影响。Vulkan ICD 要用 `libEGL_nvidia.so.0` 而不是 `libGLX_nvidia.so.0`。
- **AutoDL 默认 pip 源极慢**：换清华源；`flatdict==4.0.1` 需要 `setuptools<81` + `--no-build-isolation`；instinct_rl 依赖没锁版本，用 `server_setup/constraints.txt` 锁住 onnx/protobuf。

## 7. 致谢与许可

代码、补丁和动作参考数据均来自 / 派生自 [project-instinct/InstinctLab](https://github.com/project-instinct/InstinctLab) 与 [project-instinct/instinct_rl](https://github.com/project-instinct/instinct_rl)，遵循其 **CC BY-NC 4.0** 许可（见 `LICENSE`），仅限非商业用途。请引用原论文 *Hiking in the Wild*（Project Instinct）。

本复现训练出的策略后续被用作 [sonic-perception-student](https://github.com/kyriegg/sonic-perception-student) 中 DAgger 蒸馏的 teacher。

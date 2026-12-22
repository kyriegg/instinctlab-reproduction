# Project Instinct 复现 — 服务器部署包

目标:原样复现论文实验(任务 `Instinct-Parkour-Target-Amp-G1-v0`,num_envs=4096,max_iterations=30000)。
不改任何超参,只打了运行必需的两处补丁。

## 包内文件

| 文件 | 作用 |
|---|---|
| `setup_server.sh` | 装系统库、建 Python 3.10 环境、克隆三个仓库并固定到本地用的 commit、打补丁、装依赖、解压数据、自动跑校验 |
| `env.sh` | 公共环境变量(工作目录自动选 `/root/autodl-tmp` 或 `/workspace`) |
| `verify_env.sh` | 检查 GPU、内存、包路径是否指向本项目、trimesh API、数据文件 |
| `bench.sh` | 短跑真实任务,输出显存峰值、每次迭代耗时、30000 次的预计时长 |
| `train.sh` | 在 tmux 里启动完整训练,支持断点续训 |
| `instinctlab_required.patch` | 两处必需补丁(见下) |
| `parkour_motion_reference.zip` | 动作参考数据(2.7MB,不在 git 里) |

## 使用步骤(AutoDL 为例,RunPod 同理)

1. 整个 `server_setup/` 目录上传到服务器(约 2.7MB),`cd` 进去。
2. **无卡模式开机**(AutoDL 每小时很便宜),运行 `bash setup_server.sh`。
   克隆仓库和下载 isaacsim 要下几个 GB,先在无卡模式下慢慢装。
   末尾的校验里 `torch.cuda` 会显示 FAIL,这是正常的,因为没有 GPU。
3. 关机,切换成 1 张 RTX 4090 再开机,运行:
   ```
   bash verify_env.sh      # 必须全部 PASS
   bash bench.sh 64 2      # 能启动吗
   bash bench.sh 1024 10   # 中等规模
   bash bench.sh 4096 20   # 论文规模,看显存峰值和预计总时长
   ```
4. 没问题就 `bash train.sh` 开始正式训练。`tmux attach -t instinct_train` 查看,`Ctrl+b` 再按 `d` 退出但不中断。
5. 训练产物在 `$WORK/logs`,用完记得下载(AutoDL 可以用 JupyterLab 或 `scp`)。

## 与上游的差异(仅此两处)

1. `g1_parkour_target_amp_cfg.py`:数据路径从写死的 `~/Datasets` 改为读环境变量 `INSTINCT_MOTION_DIR`,
   默认值仍是原来的 `~/Datasets`。这份数据不在 git 里,必须指到 zip 解压出来的位置。
2. `terrain_importer.py`:`mesh.remove_duplicate_faces()` 换成 `mesh.update_faces(mesh.unique_faces())`。
   新版 trimesh 删掉了旧方法,在你笔记本上(trimesh 5.1.0)验证过。

其余都是上游原样:
- IsaacLab `9be0de5`,InstinctLab `74bca3e`,instinct_rl `909a7ac`。
- Isaac Sim 4.5.0,torch 2.5.1(cu118)。
- 你笔记本上为规避 Intel 核显 Vulkan 冲突而关掉 `app.vulkan` 的改动**没有**带过来,服务器上保持上游默认。
- `save_interval` 保持上游的 5000,没有改。想加密存档要改 agent cfg,那就算偏离上游了,自己决定。

## 断点续训

```
bash train.sh --resume --load_run <$WORK/logs 下的时间戳目录名> --checkpoint model_5000.pt
```

## 常见问题

- **`verify_env.sh` 里某个包的路径不在 `$WORK` 下**:说明有别的 isaaclab 抢先被导入了。先看 `python -c "import isaaclab; print(isaaclab.__file__)"`。
- **启动时报 Vulkan / "Failed to create any GPU devices"**:先看 `ls /etc/vulkan/icd.d /usr/share/vulkan/icd.d`。
  `setup_server.sh` 会在缺 `nvidia_icd.json` 时尽量补上。仍然不行就是容器没挂图形驱动库,换 RunPod 或 AWS 完整虚拟机。
  AutoDL 容器里 `libGLX_nvidia.so.0` 做入口会报 `Could not get 'vkCreateInstance'`,改成 `libEGL_nvidia.so.0` 就好;脚本现在优先写 EGL。
- **AutoDL 上开渲染(`play.py --video`、`--enable_cameras`)直接段错误**:2026-09-24 在驱动 595 的 4090 容器上确认,
  连 IsaacLab 空场景 `create_empty.py --enable_cameras` 都崩在 `librtx.scenedb.plugin.so`。不开渲染的训练和评估不受影响。
  录视频请在本地笔记本做,见上一级目录的 `README_2026-09-24_play与评估.md`。
- **4096 环境 OOM**:论文作者用的是单张 4090,大概率放得下。真放不下再换 48GB 显卡(L40S / A6000),不要改 num_envs,否则就不是原实验了。
- **`pip` 下载 isaacsim 很慢**:换到 `/etc/network_turbo` 已关闭的状态重试,或者换网络更好的平台。

# Radiance on WSL2 / RX 7000 series

> 非官方社区部署方案，与 Radiance 上游无隶属关系。
> Unofficial community deployment kit; not affiliated with the Radiance project.

[中文](#中文) ｜ [English](#english)

---

<a id="中文"></a>
## 中文

在 Windows 11 + WSL2 + RX 7000 系显卡上跑 [Radiance](https://codeberg.org/StillDeadcode/radiance)（OpenAI 兼容接口），从补丁、构建、配置到验收，全部脚本化。

### 实测（RX 7900 XT 20 GB / Ryzen 9 7950X，256 token 生成、温度 0、冷启动）

| 上下文 | **Radiance + IQ3R-V4** prefill / decode | Strata（UD-IQ4_XS + IQ4_NL PLE）prefill / decode |
|---|---|---:|
| ~34.5k | **3,992 / 302** | 1,315 / 88.8 |
| ~471–493k | **2,994 / 186** | 1,210 / 75.1 |

- **prefill：Radiance 快 2.5–3.0 倍**，**decode 快 2.5–3.4 倍**
- 两边的数字都取自**各自的引擎日志**（`done from ... ttft=... tok/s` / `serve: prompt ... generated in ...`），不是客户端计时——客户端按"首包到结束"算会被服务端缓冲骗到虚高
- Strata 的 tokenizer 对同一段文本少 4–5% token（471,323 vs 493,473），即它处理的输入略少
- ⚠️ 两者模型量化不同（IQR-V4 vs IQ4_XS/IQ4_NL），**不是纯引擎对比**

**整机占用**（同一台机、Windows 侧取数：先 `wsl --shutdown` 得到空载基线，再分别只跑一个引擎，取增量）：

| | 显存 | 主机内存 | 合计 |
|---|---:|---:|---:|
| **Radiance + IQ3R-V4** | 17.4 GB | 25.8 GB | **43.2 GB** |
| **Strata IQ4_XS** | 15.8 GB | 31.3 GB | **47.1 GB** |

> 空载基线：RAM 18.6 GB / 显存 1.8 GB。主机内存增量含加载容器时的文件缓存（Strata 主要靠 mmap），进程实际工作集比这个数小。两者合计相差约 4 GB，Radiance 多吃显存、少吃内存。

启动约 40 s；单次样本，机器状态不同时段可差 20%。

### 快速开始

```bash
MODEL=iq3r ./build.sh            # 前置 + 源码 + 补丁 + 编译 + 装起停脚本（32 核约 6 分钟）
cp configs/qwen4-iq3r-1m.yaml /opt/
./run.sh -d                      # 后台起服务，约 40 s 就绪
./run.sh --probe                 # 只想验证能不能起：起→等就绪→优雅停
CONFIG=/opt/qwen4-iq3r-1m.yaml bash scripts/verify.sh   # 完整验收（含视觉）
python3 bench/bench.py --target 30000 --seed 7          # 复现 README 里的数字
```

### 目录

| 路径 | 内容 |
|---|---|
| `build.sh` / `run.sh` | 根目录入口：一条命令构建 / 起停服务（`-d`、`--stop`、`--stop-graceful`、`--probe`） |
| `configs/` | `qwen4-iq3r-1m.yaml`（推荐）、`qwen4-iq4r-1m.yaml`（质量优先，prefill 慢 25–30%） |
| `bench/` | `bench.py`：按目标长度拼 prompt，测 prefill / decode（数据取自引擎日志） |
| `patches/` | 7 个 WSL2/DXG 补丁，按序打；`deploy.sh` 会补上打不上的 hunk |
| `scripts/` | `prepare.sh`、`deploy.sh`、`verify.sh`、`doctor.sh`、起停 4 件套 |
| `docs/` | [`DEPLOY.md`](docs/DEPLOY.md)（部署，含图像识别附录）、[`TROUBLESHOOT.md`](docs/TROUBLESHOOT.md)（故障排查） |

### 要求

Windows 11（虚拟化开启）+ AMD Adrenalin 驱动；磁盘 ≥150 GB；内存 ≥32 GiB 可用；gfx1100 / 20 GB 起。

### 三个容易踩的点

1. **`RADIANCE_NO_PRELOAD=1` 必须导出**：补丁 0002 的预载代码已编进二进制，少了它会崩在 `bundle_code_object`。
2. **WSL 下链式派发永远关闭**（没有 `/dev/kfd`，kernargs 只能进主机内存）。别指望 2.8 的"链式更快"，强开会把 decode 打到 45 tok/s。
3. **测性能至少 256 token**：64 token 会把预热算进 decode，长上下文会被低估一倍多；同一 prompt 连测还会命中前缀缓存。

### 来源与致谢

补丁 0001–0004 来自 **[bruns20/radiance-wsl](https://github.com/bruns20/radiance-wsl)** 的非官方 WSL2 移植项目，其中 0001/0002 是 godzillakong 在 [codeberg #341](https://codeberg.org/StillDeadcode/radiance/issues/341) 的工作，0003/0004 由 bruns20 完成；本仓库在它们之上补了 0005–0007、WSL 下的两处源码改动、配置、脚本与文档。本仓库的目录约定（根目录 `build.sh` / `run.sh`、`patches/`、`bench/`）也参考了那个项目。

### 许可

Apache-2.0，见 [`LICENSE`](LICENSE) 与 [`NOTICE`](NOTICE)：补丁 0001–0004 来自社区 PR（codeberg #341，作者 godzillakong / bruns20），0005–0007 与本仓库其余文件为自制。模型容器不随仓库分发，需从 Hugging Face 自行下载（各自的许可）。补丁逐个说明见 [`patches/README.md`](patches/README.md)。

---

<a id="english"></a>
## English

Run [Radiance](https://codeberg.org/StillDeadcode/radiance) (OpenAI-compatible) on Windows 11 + WSL2 + a Radeon RX 7000 card. Patches, build, configuration and acceptance are all scripted.

### Measured (RX 7900 XT 20 GB / Ryzen 9 7950X, 256-token generations, temperature 0, cold start)

| Context | **Radiance + IQ3R-V4** prefill / decode | Strata (UD-IQ4_XS + IQ4_NL PLE) prefill / decode |
|---|---|---:|
| ~34.5k | **3,992 / 302** | 1,315 / 88.8 |
| ~471–493k | **2,994 / 186** | 1,210 / 75.1 |

- **prefill: Radiance is 2.5–3.0× faster**; **decode: 2.5–3.4× faster**
- Both columns come from each engine's **own log** (`done from ... ttft=... tok/s` / `serve: prompt ... generated in ...`), not client timing — client "first byte to last byte" numbers are inflated when the server buffers its output
- Strata's tokenizer produces 4–5% fewer tokens for the same text (471,323 vs 493,473), so it reads slightly less input
- ⚠️ The two use different quantizations (IQR-V4 vs IQ4_XS/IQ4_NL), so this is **not** a pure engine comparison

**Whole-machine footprint** (same machine, measured on the Windows side: `wsl --shutdown` for a clean idle baseline, then one engine at a time, deltas shown):

| | VRAM | Host RAM | Total |
|---|---:|---:|---:|
| **Radiance + IQ3R-V4** | 17.4 GB | 25.8 GB | **43.2 GB** |
| **Strata IQ4_XS** | 15.8 GB | 31.3 GB | **47.1 GB** |

> Idle baseline: RAM 18.6 GB, VRAM 1.8 GB. The RAM delta includes file cache from loading the container (Strata mostly mmaps it), so the process working set is smaller. The two totals are ~4 GB apart: Radiance takes more VRAM, less RAM.

~40 s to serve; single samples, ±20% between runs.

### Quick start

```bash
MODEL=iq3r ./build.sh            # prereqs + source + patches + build + installs the start/stop scripts
cp configs/qwen4-iq3r-1m.yaml /opt/
./run.sh -d                      # serve in the background, ready in ~40 s
./run.sh --probe                 # just check it starts: start, wait, graceful stop
CONFIG=/opt/qwen4-iq3r-1m.yaml bash scripts/verify.sh   # full acceptance (incl. vision)
python3 bench/bench.py --target 30000 --seed 7          # reproduce the numbers above
```

### Layout

| Path | Contents |
|---|---|
| `build.sh` / `run.sh` | Root entry points: one command to build / to serve (`-d`, `--stop`, `--stop-graceful`, `--probe`) |
| `configs/` | `qwen4-iq3r-1m.yaml` (recommended), `qwen4-iq4r-1m.yaml` (higher quality, 25–30% slower prefill) |
| `bench/` | `bench.py`: builds a prompt of a target length, reports prefill / decode from the engine log |
| `patches/` | 7 WSL2/DXG patches; hunks that no longer apply are filled in by `deploy.sh` |
| `scripts/` | `prepare.sh`, `deploy.sh`, `verify.sh`, `doctor.sh`, four start/stop scripts |
| `docs/` | [`DEPLOY.md`](docs/DEPLOY.md) (deployment, with a vision appendix), [`TROUBLESHOOT.md`](docs/TROUBLESHOOT.md) |

### Requirements

Windows 11 with virtualisation; AMD Adrenalin driver; ≥150 GB disk; ≥32 GiB usable RAM; gfx1100 with 20 GB or more.

### Three traps

1. **`RADIANCE_NO_PRELOAD=1` is mandatory** — patch 0002's preload is compiled in, and without the variable the engine dies in `bundle_code_object`.
2. **Chained dispatch is always off under WSL** (no `/dev/kfd`, so kernargs stay in host memory). Do not chase "chaining is faster"; forcing it drops decode to 45 tok/s.
3. **Benchmark with ≥256 tokens** — 64-token runs fold warm-up into decode and halve long-context numbers; repeating the same prompt also hits the prefix cache.

### Credits

Patches 0001–0004 come from **[bruns20/radiance-wsl](https://github.com/bruns20/radiance-wsl)**, an unofficial WSL2 port; 0001/0002 are godzillakong's work from [codeberg #341](https://codeberg.org/StillDeadcode/radiance/issues/341), 0003/0004 were written by bruns20. This repository adds patches 0005–0007, the two WSL-specific source edits, configs, scripts and docs — and follows that project's layout conventions (root `build.sh` / `run.sh`, `patches/`, `bench/`).

### License

Apache-2.0, see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE). Patches 0001–0004 come from the community pull request codeberg #341 (authors godzillakong and bruns20); 0005–0007 and everything else here were written for this repository. Model containers are not bundled — download them from Hugging Face under their own terms. Per-patch notes: [`patches/README.md`](patches/README.md).

# Radiance on WSL2 / RX 7000 series

> 非官方社区部署方案，与 Radiance 上游无隶属关系。
> Unofficial community deployment kit; not affiliated with the Radiance project.

[中文](#中文) ｜ [English](#english)

---

<a id="中文"></a>
## 中文

在 Windows 11 + WSL2 + RX 7000 系显卡上跑 [Radiance](https://codeberg.org/StillDeadcode/radiance)（OpenAI 兼容接口），从补丁、构建、配置到验收，全部脚本化。长上下文 prefill 约为 Strata 的 2.9 倍，decode 与它打平。

### 实测（RX 7900 XT 20 GB，[llama-benchy](https://github.com/ahmetoner/llama-benchy) 0.4.0，单并发）

| 测试 | **Radiance + IQ3R-V4** | Strata（UD-IQ4_XS） |
|---|---:|---:|
| prefill 512 token（空上下文） | **2,791 t/s** | 459 t/s |
| decode 256 token（空上下文） | 119.1 t/s | 101.8 t/s |
| 30k 上下文首字（ttfr） | **6.8 s** | 19.4 s |
| decode 256 token（30k 上下文） | 98.5 t/s | **106.8 t/s** |

- **prefill 快约 2.9 倍**，30k 上下文的首字延迟从 19.4 s 降到 6.8 s——这是真实使用里最明显的差别
- **decode 基本打平**：空上下文 119 vs 102，30k 下 98.5 vs 106.8（Strata 略高）。别信"decode 快三倍"，那是测法造成的假象
- 早先一版数据（prefill 3,992 / decode 302）用的是句子打散重排的 prompt，模型输出容易自重复，投机解码命中率被抬高；同一模型换成散文 prompt，decode 会从 336 掉到 113。这类数字不能当"引擎速度"用

**整机占用**（同一台机、Windows 侧取数：先 `wsl --shutdown` 得到空载基线，再分别只跑一个引擎，取增量）：

| | 显存 | 主机内存 | 合计 |
|---|---:|---:|---:|
| **Radiance + IQ3R-V4** | 17.4 GB | 25.8 GB | **43.2 GB** |
| **Strata IQ4_XS** | 15.8 GB | 31.3 GB | **47.1 GB** |

> 空载基线：RAM 18.6 GB / 显存 1.8 GB。主机内存增量含加载容器时的文件缓存（两边都会把模型文件映射进页缓存），进程实际工作集比这个数小。两者合计相差约 4 GB，Radiance 多吃显存、少吃内存。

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

Run [Radiance](https://codeberg.org/StillDeadcode/radiance) (OpenAI-compatible) on Windows 11 + WSL2 + a Radeon RX 7000 card. Patches, build, configuration and acceptance are all scripted. Long-context prefill is ~2.9x Strata's; decode is on par.

### Measured (RX 7900 XT 20 GB, [llama-benchy](https://github.com/ahmetoner/llama-benchy) 0.4.0, concurrency 1)

| Test | **Radiance + IQ3R-V4** | Strata (UD-IQ4_XS) |
|---|---:|---:|
| prefill 512 tokens (empty context) | **2,791 t/s** | 459 t/s |
| decode 256 tokens (empty context) | 119.1 t/s | 101.8 t/s |
| 30k context, time to first token | **6.8 s** | 19.4 s |
| decode 256 tokens at 30k context | 98.5 t/s | **106.8 t/s** |

- **prefill is ~2.9x faster**; at 30k the first token arrives in 6.8 s instead of 19.4 s — the difference you actually feel
- **decode is a wash**: 119 vs 102 at empty context, 98.5 vs 106.8 at 30k (Strata slightly ahead). An earlier table claiming "decode 2.5-3.4x faster" was an artifact of the test prompt
- That earlier data (prefill 3,992 / decode 302) used a shuffled-sentence prompt whose output repeats itself, which inflates speculative decoding; the same model drops from 336 to 113 tok/s when asked for prose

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

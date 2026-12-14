CPU-tail 版本：单卡 tp 1 的 512 宽专家终于能进 CPU-tail 的准入（补丁 0009），高上下文 decode 提升 60–90%；
新增 IQ8R 的 512K + 4096 分块推荐配置；更正「必须设 `RADIANCE_NO_PRELOAD=1`」的错误——它正是
`0x141 VIDEO_ENGINE_TIMEOUT_DETECTED` 挂死的根因。

## 包含

- **补丁 0009**：`core/runtime/cputail.h` 的 `kCtFbFf` 384→512。`Ctx::ct_post` 用每个 rank 的
  专家宽度（`n_ff_exp`，单卡 512）比这个常量，单卡下 512 > 384 → 每层直接 `return 0`，
  tail 报 `armed` 却一层都不接管，而且**没有任何日志**。修好后：
  - 1M 窗口：30k decode 29.6 → 41.3 t/s（+38%），500K decode 15.7 → 25.1 t/s（+60%）
  - 512K 窗口 + chunk 4096：0 ctx tg256 44.7 → 65.1（+46%），30k decode 32.6 → 57.9（+78%），
    500K decode 18.6 → 35.2（+89%）
- **`configs/swift-iq8r-512k-c4096.yaml`**：IQ8R（54.2 GiB）+ 512K 窗口 + 4096 分块 + `checkpoint-interval: 4096`
  + `num-speculative-tokens: 7` + headroom 1024。20 GB 卡实测：0 ctx tg256 **65.1 t/s**、
  30k prefill **1,863 t/s** / decode **57.9 t/s**、500K prefill **1,800 t/s** / decode **35.2 t/s**。
- **不再设 `RADIANCE_NO_PRELOAD`**：模块在 kernel 运行中懒加载会挂死 WSL2/DXG 队列（主机写出
  `0x141 VIDEO_ENGINE_TIMEOUT_DETECTED` 的 WATCHDOG dump；gdb 里 rank 线程卡在 `module_load`、
  step 线程等 `RankBarrier`）。启动预载 3955 个 kernel（约 240 ms）后不再出现；此前「预载崩在
  `bundle_code_object`」只对旧构建成立。
- **补丁 0010**：8192 条派发环形缓冲（无同步），stuck-exit 前 dump。**默认不装**，`RAD_DEBUG=1` 才打。
- **`scripts/deploy.sh`**：默认补丁集改为 0001–0005 + 0007–0009；0006（`RADIANCE_TRACE_ISSUE`）
  和 0010 归到 `RAD_DEBUG=1`；新增 0009 的检查。
- **文档更正**：`TROUBLESHOOT.md` 新增 #31（懒加载挂死：症状 / 原因 / 处置），#5 标注只对旧构建；
  `DEPLOY.md`、`patches/README.md` 的生命周期说明与补丁表（0009、0010）同步。
- `scripts/run-radiance.sh` 去掉 `RADIANCE_NO_PRELOAD=1`。

## 分块尺寸的限制（QSA score plane）

`qsa_rows × (max-model-len / 4) × 4 B ≤ 2 GiB`，所以 chunk 上限随上下文线性缩小：

| chunk | 最大窗口 |
|---:|---:|
| 2048 | 1M |
| 4096 | 512K |
| 8192 | 256K |

另外 chunk 实际值被 `checkpoint-interval` 截断（日志 `prefill chunks of at most N (the checkpoint interval, not the budget)`），
要 4096 还得把 `checkpoint-interval` 设成 4096。1M 下开 4096 的唯一办法是 `prefill-span: 2`
（plane 按 2048 的 piece 行数算），但要付 span arena 的显存。

实测（IQ8R，tail 12 / spec 7 / headroom 1024 / i4r / preload 开）：

| 配置 | prefill（30k） | decode（30k） | 备注 |
|---|---:|---:|---|
| 1M / 2048 | 1,304 t/s | 60.2 t/s | 默认 1M 档 |
| **512K / 4096** | **1,863 t/s** | **57.9 t/s** | 推荐；500K prefill 1,800 |
| 256K / 4096 | 1,909 t/s | 61.7 t/s | 窗口只有一半 |
| 256K / 8192 | 2,118 t/s | 44.8 t/s | arena 3.58 GiB |

**IQ3R 1M + chunk 4096 + `prefill-span: 2`**：prefill 4,667 vs 基线 4,684 t/s（无收益，decode 也略低），
**不采纳**——IQ3R 的 1M 配置保持 chunk 2048。

## 已知取舍

- 预载 3955 个 kernel 占约 **0.44 GiB 显存**（`already held` 880 MiB → 1.29 GiB，1M 下 experts 4.95 → 4.50 GiB），
  换的是不再挂死。
- `prefix-cache-mib` 是**主机内存**（不是硬盘缓存）；调试时设为 0，需要前缀复用时再开。
  硬盘上的持久化是另一个键 `prefix-cache-save`。
- `host-pool-mib: 30720` 时模型实际需要 25.37 GiB（23.59 专家 + 1.78 其它），别降到 26 GiB 以下。
- 主机 64 GB / WSL 48 GB：48 GB VM + 30 GiB host pool 会把物理内存挤满，需 `wsl --shutdown`
  或靠页面文件兜底；切换配置时不要只 `pkill`。

## 其他

- IQ8R 容器不随仓库分发：`davetha/Swift-Qwen4-35B-A3B-Radiance-IQ8R-V4-DFlash2`
  （58,201,735,168 B；sha256 `4de8b25e…2cbe5e`），解压到 `/opt/models/swift-qwen4-35b-a3b-iq8r-v4-df2.rad`。
- 8GB/16GB 显存的卡不适用 512K/4096 档（KV 与 experts 放不下），仍用 IQ3R 1M 配置。

---

The CPU-tail release: the 512-wide experts of a single-rank (tp 1) deployment finally pass CPU-tail's
admission (patch 0009), lifting high-context decode by 60-90%. A recommended IQ8R config for
512K + 4096-token chunks is added, and the "set RADIANCE_NO_PRELOAD=1" advice is corrected — it was
the root cause of the `0x141 VIDEO_ENGINE_TIMEOUT_DETECTED` hangs.

## What is included

- **Patch 0009**: `kCtFbFf` 384→512 in `core/runtime/cputail.h`. `Ctx::ct_post` compares the per-rank
  expert width (`n_ff_exp`, 512 at tp 1) against that constant; with 512 > 384 every layer returned 0,
  the tail reported `armed` yet took nothing, with **no log line**. After the fix:
  - 1M window: 30k decode 29.6 → 41.3 t/s (+38%), 500K decode 15.7 → 25.1 t/s (+60%)
  - 512K window + chunk 4096: 0-ctx tg256 44.7 → 65.1 (+46%), 30k decode 32.6 → 57.9 (+78%),
    500K decode 18.6 → 35.2 (+89%)
- **`configs/swift-iq8r-512k-c4096.yaml`**: IQ8R (54.2 GiB) + 512K window + 4096-token chunks +
  `checkpoint-interval: 4096` + `num-speculative-tokens: 7` + headroom 1024. Measured on a 20 GB card:
  0-ctx tg256 **65.1 t/s**, 30k prefill **1,863 t/s** / decode **57.9 t/s**, 500K prefill **1,800 t/s** /
  decode **35.2 t/s**.
- **Do not set `RADIANCE_NO_PRELOAD`**: loading a module while a kernel runs hangs the WSL2/DXG queue
  (the host writes a `0x141 VIDEO_ENGINE_TIMEOUT_DETECTED` WATCHDOG dump; in gdb the rank thread sits
  in `module_load` and the step thread on `RankBarrier`). Preloading all 3955 kernels at start
  (~240 ms) removes it; the old "the preload segfaults in `bundle_code_object`" note holds for older
  builds only.
- **Patch 0010**: an 8192-slot dispatch ring (no synchronisation), dumped before the stuck-exit.
  **Off by default**; apply it with `RAD_DEBUG=1`.
- **`scripts/deploy.sh`**: the default patch set is now 0001–0005 + 0007–0009; 0006
  (`RADIANCE_TRACE_ISSUE`) and 0010 went behind `RAD_DEBUG=1`; a 0009 check was added.
- **Doc fixes**: `TROUBLESHOOT.md` gains #31 (the lazy-load hang: symptom / cause / fix) and marks #5
  as old-build only; `DEPLOY.md` and `patches/README.md` get the lifecycle note and the 0009 / 0010 rows.
- `scripts/run-radiance.sh` drops `RADIANCE_NO_PRELOAD=1`.

## Chunk-size limits (QSA score plane)

`qsa_rows × (max-model-len / 4) × 4 B ≤ 2 GiB`, so the chunk ceiling shrinks linearly with context:

| chunk | largest window |
|---:|---:|
| 2048 | 1M |
| 4096 | 512K |
| 8192 | 256K |

The effective chunk is also capped by `checkpoint-interval` (the log says `prefill chunks of at most N
(the checkpoint interval, not the budget)`); 4096 also needs `checkpoint-interval: 4096`. The only
way to use 4096 at 1M is `prefill-span: 2` (the plane is then sized by the 2048 piece rows), at the
cost of the span arena's VRAM.

Measured (IQ8R, tail 12 / spec 7 / headroom 1024 / i4r / preload on):

| config | prefill (30k) | decode (30k) | note |
|---|---:|---:|---|
| 1M / 2048 | 1,304 t/s | 60.2 t/s | default 1M setting |
| **512K / 4096** | **1,863 t/s** | **57.9 t/s** | recommended; 500K prefill 1,800 |
| 256K / 4096 | 1,909 t/s | 61.7 t/s | half the window |
| 256K / 8192 | 2,118 t/s | 44.8 t/s | arena 3.58 GiB |

**IQ3R 1M + chunk 4096 + `prefill-span: 2`**: prefill 4,667 vs the 4,684 t/s baseline (no gain, decode
slightly lower), **not adopted** — the IQ3R 1M config keeps chunk 2048.

## Trade-offs

- Preloading 3955 kernels costs about **0.44 GiB of VRAM** (`already held` 880 MiB → 1.29 GiB; experts
  4.95 → 4.50 GiB at 1M); it buys stability.
- `prefix-cache-mib` is **host memory** (not a disk cache); set it to 0 while debugging. Persistence
  across restarts is the separate `prefix-cache-save` key.
- With `host-pool-mib: 30720` the model actually needs 25.37 GiB (23.59 experts + 1.78 other) — do not
  go below ~26 GiB.
- 64 GB host / 48 GB WSL2: a 48 GB VM plus a 30 GiB host pool fills physical RAM; use `wsl --shutdown`
  or let the pagefile absorb it. Do not just `pkill` when switching configs.

## Other

- The IQ8R container is not shipped here: `davetha/Swift-Qwen4-35B-A3B-Radiance-IQ8R-V4-DFlash2`
  (58,201,735,168 B; sha256 `4de8b25e…2cbe5e`), unpacked to
  `/opt/models/swift-qwen4-35b-a3b-iq8r-v4-df2.rad`.
- 8/16 GB cards cannot hold the 512K/4096 setting; keep the IQ3R 1M config there.

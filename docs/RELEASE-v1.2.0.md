CPU-tail 版本：单卡 tp 1 的 512 宽专家终于能进 CPU-tail 的准入（补丁 0009），高上下文 decode 提升 60–90%；
新增 IQ8R 的 512K + 4096 分块推荐配置。

## 包含

- **补丁 0009**：`core/runtime/cputail.h` 的 `kCtFbFf` 384→512。`Ctx::ct_post` 用每个 rank 的
  专家宽度（`n_ff_exp`，单卡 512）比这个常量，单卡下 512 > 384 → 每层直接 `return 0`，
  tail 报 `armed` 却一层都不接管，而且**没有任何日志**。修好后：

  | 场景 | tail 关 | tail 开 | 变化 |
  |---|---:|---:|---:|
  | 1M，30k decode | 29.6 | 41.3 | +38% |
  | 1M，500K decode | 15.7 | 25.1 | +60% |
  | 512K/4096，0 ctx tg256 | 44.7 | 65.1 | +46% |
  | 512K/4096，30k decode | 32.6 | 57.9 | +78% |
  | 512K/4096，500K decode | 18.6 | 35.2 | +89% |

- **`configs/swift-iq8r-512k-c4096.yaml`**：IQ8R（54.2 GiB）+ 512K 窗口 + 4096 分块 +
  `checkpoint-interval: 4096` + headroom 1024。20 GB 卡实测：0 ctx tg256 **65.1 t/s**、
  30k prefill **1,863 t/s** / decode **57.9 t/s**、500K prefill **1,800 t/s** / decode **35.2 t/s**。
- **补丁 0010**：8192 条派发环形缓冲（无同步），stuck-exit 前 dump。**默认不装**，`RAD_DEBUG=1` 才打。
- **`scripts/deploy.sh`**：默认补丁集改为 0001–0005 + 0007–0009；0006（`RADIANCE_TRACE_ISSUE`）
  和 0010 归到 `RAD_DEBUG=1`；新增 0009 的检查。

## chunk 档对比

实测（IQ8R，tail 12 / headroom 1024 / i4r / preload 开）：

| 配置 | prefill（30k） | decode（30k） | 备注 |
|---|---:|---:|---|
| 1M / 2048 | 1,304 t/s | 60.2 t/s | 默认 1M 档 |
| **512K / 4096** | **1,863 t/s** | **57.9 t/s** | 推荐；500K prefill 1,800 |
| 256K / 4096 | 1,909 t/s | 61.7 t/s | 窗口只有一半 |
| 256K / 8192 | 2,118 t/s | 44.8 t/s | arena 3.58 GiB |

**IQ3R 1M + chunk 4096 + `prefill-span: 2`**：prefill 4,667 vs 基线 4,684 t/s（无收益），
**不采纳**——IQ3R 的 1M 配置保持 chunk 2048。

## 已知取舍

- `prefix-cache-mib` 是**主机内存**（不是硬盘缓存）；需要前缀复用时才开，硬盘上的持久化是另一个键
  `prefix-cache-save`。
- `host-pool-mib: 30720` 时模型实际需要 25.37 GiB（23.59 专家 + 1.78 其它），别降到 26 GiB 以下。
- 主机 64 GB / WSL 48 GB：48 GB VM + 30 GiB host pool 会把物理内存挤满，需 `wsl --shutdown`
  或靠页面文件兜底。

## 其他

- IQ8R 容器不随仓库分发：`davetha/Swift-Qwen4-35B-A3B-Radiance-IQ8R-V4-DFlash2`
  （58,201,735,168 B；sha256 `4de8b25e…2cbe5e`），解压到 `/opt/models/swift-qwen4-35b-a3b-iq8r-v4-df2.rad`。
- 8GB/16GB 显存的卡不适用 512K/4096 档（KV 与 experts 放不下），仍用 IQ3R 1M 配置。

---

The CPU-tail release: the 512-wide experts of a single-rank (tp 1) deployment finally pass CPU-tail's
admission (patch 0009), lifting high-context decode by 60-90%. A recommended IQ8R config for
512K + 4096-token chunks is added.

## What is included

- **Patch 0009**: `kCtFbFf` 384→512 in `core/runtime/cputail.h`. `Ctx::ct_post` compares the per-rank
  expert width (`n_ff_exp`, 512 at tp 1) against that constant; with 512 > 384 every layer returned 0,
  the tail reported `armed` yet took nothing, with **no log line**. After the fix:

  | case | tail off | tail on | change |
  |---|---:|---:|---:|
  | 1M, 30k decode | 29.6 | 41.3 | +38% |
  | 1M, 500K decode | 15.7 | 25.1 | +60% |
  | 512K/4096, 0-ctx tg256 | 44.7 | 65.1 | +46% |
  | 512K/4096, 30k decode | 32.6 | 57.9 | +78% |
  | 512K/4096, 500K decode | 18.6 | 35.2 | +89% |

- **`configs/swift-iq8r-512k-c4096.yaml`**: IQ8R (54.2 GiB) + 512K window + 4096-token chunks +
  `checkpoint-interval: 4096` + headroom 1024. Measured on a 20 GB card: 0-ctx tg256 **65.1 t/s**,
  30k prefill **1,863 t/s** / decode **57.9 t/s**, 500K prefill **1,800 t/s** / decode **35.2 t/s**.
- **Patch 0010**: an 8192-slot dispatch ring (no synchronisation), dumped before the stuck-exit.
  **Off by default**; apply it with `RAD_DEBUG=1`.
- **`scripts/deploy.sh`**: the default patch set is now 0001–0005 + 0007–0009; 0006
  (`RADIANCE_TRACE_ISSUE`) and 0010 went behind `RAD_DEBUG=1`; a 0009 check was added.

## Chunk settings

Measured (IQ8R, tail 12 / headroom 1024 / i4r / preload on):

| config | prefill (30k) | decode (30k) | note |
|---|---:|---:|---|
| 1M / 2048 | 1,304 t/s | 60.2 t/s | default 1M setting |
| **512K / 4096** | **1,863 t/s** | **57.9 t/s** | recommended; 500K prefill 1,800 |
| 256K / 4096 | 1,909 t/s | 61.7 t/s | half the window |
| 256K / 8192 | 2,118 t/s | 44.8 t/s | arena 3.58 GiB |

**IQ3R 1M + chunk 4096 + `prefill-span: 2`**: prefill 4,667 vs the 4,684 t/s baseline (no gain),
**not adopted** — the IQ3R 1M config keeps chunk 2048.

## Trade-offs

- `prefix-cache-mib` is **host memory** (not a disk cache); turn it on only for prefix reuse, and the
  cross-restart persistence is the separate `prefix-cache-save` key.
- With `host-pool-mib: 30720` the model actually needs 25.37 GiB (23.59 experts + 1.78 other) — do not
  go below ~26 GiB.
- 64 GB host / 48 GB WSL2: a 48 GB VM plus a 30 GiB host pool fills physical RAM; use `wsl --shutdown`
  or let the pagefile absorb it.

## Other

- The IQ8R container is not shipped here: `davetha/Swift-Qwen4-35B-A3B-Radiance-IQ8R-V4-DFlash2`
  (58,201,735,168 B; sha256 `4de8b25e…2cbe5e`), unpacked to
  `/opt/models/swift-qwen4-35b-a3b-iq8r-v4-df2.rad`.
- 8/16 GB cards cannot hold the 512K/4096 setting; keep the IQ3R 1M config there.

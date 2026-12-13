# v1.1.0 — DFlash2 支持 + 冷请求口径的速度表

第一个版本的补充：给 gfx1100 补上了 DFlash2 草稿头缺的那个注意力 kernel，长上下文 decode 提升
13–36%；速度表改成按场景给指标（空上下文看首字、带上下文看 prefill）。

## 新增

- **补丁 0008**：`libr3d` 的窗口注意力补上 `head_dim 128 / gqa 8 / int8 缓存` 这一档。
  DFlash2 的草稿头（16 query heads over 2，window 2048）就长这样，之前 gfx1100 没有对应 kernel，
  引擎直接拒绝启动（`attn_paged ... resolved to no kernel`）。
- **`configs/qwen4-iq3r-1m-df2.yaml`**：DFlash2 + i4r KV + 1M 上下文的配置。
- **README 的速度表重写**：空上下文给 TTFT，30k / 500k 给 prefill 速率，并加了"必须用冷请求测"的脚注。

## 实测（RX 7900 XT 20 GB，llama-benchy 0.4.0，单并发）

| 指标 | Radiance + IQ3R（DFlash2） | Strata（UD-IQ4_XS） |
|---|---:|---:|
| 首字 TTFT（空上下文） | **0.15 s** | 0.96 s |
| decode 256（空上下文） | **123.9 t/s** | 101.8 t/s |
| prefill（30k 上下文） | **4,034 t/s** | 1,333 t/s |
| decode 256（30k） | **120.5 t/s** | 106.8 t/s |
| prefill（500k 上下文） | **3,341 t/s** | 1,237 t/s |
| decode 256（500k） | **98.4 t/s** | 72.5 t/s |

不开草稿头时（上一版）：decode 119.1 / 98.5 / 77.5，prefill 3,872 / 3,134。**DFlash2 主要赚的是
长上下文的 decode**（30k +22%，500k +27%）。

## 已知取舍

- **i8 KV** 让长上下文 prefill +14%，但 decode −13%；默认仍用 i4r。
- **4096 分块**只在 ≤256k 上下文时放得下（QSA plane 限制），收益 +6~9%。
- **MX3.2 + DF2** 实测比 IQ3R + DF2 慢 16%（prefill 3,381 / decode 100.7 @30k），不推荐。
- DFlash2 容器（37 GB）不随仓库分发，从 Hugging Face 的
  `Qwen4-35B-A3B-Radiance-IQ3R-V4-DFlash2` 取。

## 其他

- `scripts/stop-radiance.sh` 改成等最多 60 秒写缓存（旧版 2 秒强杀会把 200k 级存档截断成 `.tmp`）。
- `windows/` 下新增启动/停止的窗口脚本（带进度和就绪提示，`-WatchOnly` 给 DSH 自动启动用）。
- 整机占用：Radiance 17.4 GB 显存 + 25.8 GB 内存；Strata 15.8 + 31.3（空载基线起算）。

WSL 空闲占用的两个修复（ROCm HSA、WSLg），以及带图片长会话的媒体重复编码修复（补丁 0011）。

## 包含

- **媒体前缀命中跳过编码（补丁 0011，`deploy.sh` 默认安装）**：
  Radiance 2.9.0 在每个请求里都会重编码请求中的全部图片，即使图片 token 已被 prefix cache 覆盖；
  带历史图片的长会话每轮都要重跑 encoder，WSL 实测 TTFT 约 61–64 s。这是引擎本身的缺口
  （图片内容 key 已计算，但媒体就绪检查没有先查 prefix cache），不是 WSL 独有，WSL 的 pageable
  回读会放大耗时。0011 的处理：
  - 新增 `prefix-cache-media-skip` 配置项，默认 `true`；设为 `false` 可回到每轮编码的旧行为，
    方便调试；当前 `configs/` 的两个 1M 配置已显式开启。
  - 编码前用只读 probe 查 prefix cache（包含还在 host tier 的条目），命中覆盖的媒体项不再送进
    encoder；若 admission 最终拿到的复用长度不足以覆盖媒体行（restore 被截断、adoption/window
    失败、容量或淘汰），自动清掉覆盖标记并正常重编码。
  - encoder 输出回读改用可复用的 pinned landing buffer，避免 pageable D2H。
  - 实测（WSL，`qwen4-mx32-df2`，约 480k token、带历史图片）：TTFT 约 **61–64 s → 1.6–1.8 s**，
    热请求的 `encode_items` 不再增长。同一补丁也在 Windows 原生 Brilliance 2.9.0 上验证过
    （第二个相同请求 `encode_items` 2 → 1）。
- **`scripts/deploy.sh` / 补丁集**：默认补丁集移除已由上游 2.9.0 包含的 0005，并加入 0011；
  `deploy.sh check` 与 `doctor.sh` 增加 0011 检查、移除 0005 检查；0006 / 0010 仍只在
  `RAD_DEBUG=1` 时安装。
- **ROCm HSA 修复（新增 `scripts/rocr-backport.sh`，`prepare.sh prereqs` 自动调用）**：
  任一进程碰过 GPU 后，WSL 空闲时有两个线程各占 100% CPU（32 线程机器任务管理器约 6%）。
  修法是把上游 `46558b7`（ROCm/librocdxg#60）backport 到 ROCm 7.2.4：`core/runtime/runtime.cpp`
  + 新增 `core/util/poll_backoff.h`，替换 `libhsa-runtime64.so.1.18.70204`；原库备份到
  `/opt/rocm-lib-backup/`。实测空闲占用 ~195% → ~1%。
- **WSLg 关闭（`prepare.sh prereqs` 自动写入 `.wslconfig`）**：`[wsl2]` 加 `guiApplications=false`。
  WSL 启动期间 WSLg 的 `msrdc.exe` 会让独显 3D 引擎一直有占用；关闭后消失，模型走 `/dev/dxg`
  不受影响。需 `wsl --shutdown` 后生效，WSL 内 GUI 程序不再显示窗口。
- `prepare.sh prereqs` 会自动处理以上两项；`apt upgrade hsa-rocr` 覆盖库后重跑
  `scripts/rocr-backport.sh`（或 `prepare.sh prereqs`）。部署细节见 [`DEPLOY.md`](DEPLOY.md)。

---

Two WSL idle fixes (ROCm HSA and WSLg) plus the media re-encoding fix for image-heavy long sessions (patch 0011).

## What is included

- **Skip media encoding on a prefix hit (patch 0011, installed by `deploy.sh` by default)**:
  Radiance 2.9.0 re-encodes every image in a request on every turn, even when the image tokens are
  already covered by the prefix cache; image-heavy long sessions spent ~61-64 s in TTFT on WSL. This is
  an engine gap (the image content keys exist, but the media-ready check never probes the prefix cache
  first), not WSL-specific; WSL's pageable readback amplifies it. Patch 0011:
  - Adds `prefix-cache-media-skip` (default `true`; `false` restores per-turn encoding for debugging).
    Both 1M configs in `configs/` now set it explicitly.
  - Uses a read-only probe that also sees host-tier entries before queueing media; covered items skip
    the encoder. If admission's final reuse no longer covers them (restore cut, adoption/window failure,
    capacity, eviction), the marks are cleared and the media is encoded normally.
  - Uses a reusable pinned landing buffer for the encoder's output readback instead of pageable D2H.
  - Measured on WSL (`qwen4-mx32-df2`, ~480k tokens, historical images): TTFT dropped from ~61-64 s to
    **1.6-1.8 s**, and `encode_items` stopped growing on warm requests. The same patch was also verified
    on native Windows Brilliance 2.9.0 (second identical request: `encode_items` 2 -> 1).
- **`scripts/deploy.sh` / patch set**: the default set now drops 0005 (already in upstream 2.9.0) and
  includes 0011; `deploy.sh check` and `doctor.sh` check 0011 and no longer check 0005. 0006 / 0010
  still require `RAD_DEBUG=1`.
- **ROCr HSA fix (new `scripts/rocr-backport.sh`, called by `prepare.sh prereqs`)**: after any process
  touches the GPU, idle WSL keeps two threads at 100% CPU (~6% in Task Manager on 32 threads). The fix
  backports upstream `46558b7` (ROCm/librocdxg#60) to ROCm 7.2.4: `core/runtime/runtime.cpp` + new
  `core/util/poll_backoff.h`, replacing `libhsa-runtime64.so.1.18.70204`; the stock library is kept in
  `/opt/rocm-lib-backup/`. Measured idle usage: ~195% → ~1%.
- **WSLg off (`prepare.sh prereqs` writes `.wslconfig`)**: add `guiApplications=false` under `[wsl2]`.
  While WSL runs, WSLg's `msrdc.exe` keeps the discrete 3D engine busy; disabling it removes that
  usage and model compute over `/dev/dxg` is unaffected. Takes effect after `wsl --shutdown`; Linux GUI
  apps no longer show windows.
- `prepare.sh prereqs` handles both; after `apt upgrade hsa-rocr` replaces the library, rerun
  `scripts/rocr-backport.sh` (or `prepare.sh prereqs`). Deployment details: [`DEPLOY.md`](DEPLOY.md).

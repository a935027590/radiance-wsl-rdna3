> 草稿：1.3 尚未发布，内容还会继续补充。

WSL 空闲占用的两个修复：ROCm HSA 运行时空转占两核 CPU，以及 WSLg 常驻占用独显 3D。

## 包含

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

> Draft: 1.3 is not released yet; more will be added.

Two WSL idle fixes: the ROCm HSA runtime spinning two CPU cores, and WSLg holding the discrete 3D engine.

## What is included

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

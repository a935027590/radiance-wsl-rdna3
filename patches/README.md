# 补丁说明 / Patch notes

0001–0004 取自 **[bruns20/radiance-wsl](https://github.com/bruns20/radiance-wsl)**（非官方 WSL2 移植项目），
其中 0001/0002 是 godzillakong 在 [codeberg #341](https://codeberg.org/StillDeadcode/radiance/issues/341) 的工作，
0003/0004 由 bruns20 完成；0005–0007 为本仓库所写。
Patches 0001–0004 come from [bruns20/radiance-wsl](https://github.com/bruns20/radiance-wsl); 0001/0002 are
godzillakong's work from [codeberg #341](https://codeberg.org/StillDeadcode/radiance/issues/341), 0003/0004 are
bruns20's. 0005–0007 were written for this repository.

按编号顺序打；`scripts/deploy.sh` 会自动处理打不上的 hunk（见下表"备注"）。
Apply in numeric order. `scripts/deploy.sh` fills in the hunks that no longer apply (see "Notes").

| # | 触及文件 | 作用 | 来源 | 备注 |
|---|---|---|---|---|
| 0001 | `core/device/aql.cpp` 等 | 无 `/dev/kfd` 也能跑（DXG 路径、信号轮询） | bruns20/radiance-wsl · codeberg #341 · godzillakong | hunk 4 打不上，由 `deploy.sh` 补 |
| 0002 | `aql.cpp`、`device.h`、`engine.cpp` | 空闲时预载全部 kernel module | bruns20/radiance-wsl · codeberg #341 · godzillakong | `device.h` / `engine.cpp` 由脚本补；**运行期必须 `RADIANCE_NO_PRELOAD=1`**，否则崩在 `bundle_code_object` |
| 0003 | `core/device/aql.cpp` | DXG 无 GPU 虚拟内存，池整体 carve | bruns20/radiance-wsl · codeberg #341 | — |
| 0004 | `core/server/http.cpp` | `SO_REUSEADDR`，重启不撞 TIME_WAIT | bruns20/radiance-wsl · codeberg #341 | — |
| 0005 | `libr3d/r3d_rows.cpp` | 补 `hc_write_read_bf16` 设备行（bf16 容器的 hyper-connection 算子） | 本仓库 | — |
| 0006 | `core/runtime/issue.cpp` | `RADIANCE_TRACE_ISSUE=1` 时的派发追踪 | 本仓库 | 默认零开销 |
| 0007 | `core/place/planner.cpp` | `ngram-placement: disk` 时给 PLE 表保留 host 域 | 本仓库 | 只用 `disk` 才需要 |
| 0008 | `libr3d/r3dh_attn_window.hip`、`r3d_rows.cpp`、`r3d_plugin.h` | 补 head_dim 128 / gqa 8 / int8 缓存的窗口注意力 | 本仓库 | 只有用 DFlash2 草稿头才需要；不装则是不带 kernel 的一档 |

不打 0002 也可以：`deploy.sh` 会把它当"已编译但不调用"（`RADIANCE_NO_PRELOAD=1`）处理，这也是本文档的默认。
Skipping 0002 is fine: the preload is compiled in but disabled by `RADIANCE_NO_PRELOAD=1`, which is the default here.

<!--
GitHub Releases 页面怎么填（复制下面三个字段）：
  Tag name     : v1.0.0
  Release title: v1.0.0 — Radiance v2.9.0 on WSL2 / RX 7000
  Target       : main
  Release label: None（不是 pre-release）
  Binaries     : 不要传（模型容器不随仓库分发）

Release notes 正文 = 从下面「第一个版本」开始到文件末尾。
别再写一级标题（`# ...`）：GitHub 会在正文上方渲染 Release title，写了就重复成两个标题。
-->

第一个版本：把 Radiance v2.9.0 在 Windows 11 + WSL2 + RDNA3（gfx1100）上跑通的完整套件，
一条命令构建、一条命令起服务。

## 适用平台

- RX 7900 XT / XTX（gfx1100，20 GB 起）——**目前唯一实测平台**
- Windows 11 + Adrenalin 驱动 + WSL 3.x + ROCm 7.2.4 + librocdxg 1.2.2

## 实测（RX 7900 XT 20 GB，256 token 生成、温度 0、冷启动）

| 上下文 | Radiance + IQ3R-V4 | Strata（IQ4_XS） |
|---|---|---|
| ~34.5k | **3,992 / 302** tok/s | 1,315 / 88.8 tok/s |
| ~471–493k | **2,994 / 186** tok/s | 1,210 / 75.1 tok/s |

数字取自两边各自的引擎日志。整机占用（空载基线起算）：
Radiance 17.4 GB 显存 + 25.8 GB 内存；Strata 15.8 GB 显存 + 31.3 GB 内存。

## 包含

- `patches/` 7 个 WSL2/DXG 补丁 + 逐条说明（哪几个 hunk 由脚本代做）
- `scripts/` 一键准备 / 构建 / 验收 / 体检 + 起停四件套
- `configs/` IQ3R 与 IQ4R 两份配置（含 KV 前缀缓存）
- `docs/` 双语部署手册（含图像识别附录）与故障排查
- `bench/` 上下文基准脚本
- `build.sh` / `run.sh` 根目录入口

## 快速开始

```bash
MODEL=iq3r ./build.sh
cp configs/qwen4-iq3r-1m.yaml /opt/
./run.sh -d
CONFIG=/opt/qwen4-iq3r-1m.yaml bash scripts/verify.sh
```

## 已知限制

- WSL 下链式派发**永远关闭**（没有 `/dev/kfd`，kernargs 只能进主机内存）。强制开启
  （`RADIANCE_AQL_HOST_CHAIN=1`）会让 decode 从 248 掉到 45 tok/s。
- 测速至少用 256 token：64 token 会把预热算进 decode，长上下文被低估一倍多；
  同一 prompt 连测会命中前缀缓存。
- 只在 7900 XT 上验证；其他 RDNA3 卡需要自己改 `RAD_GPU`，未测试。

## 许可与来源

Apache-2.0（见 LICENSE / NOTICE）。补丁 0001–0004 来自
[bruns20/radiance-wsl](https://github.com/bruns20/radiance-wsl)，其中 0001/0002 是 godzillakong 在
[codeberg #341](https://codeberg.org/StillDeadcode/radiance/issues/341) 的工作，0003/0004 由 bruns20 完成。
本仓库非官方，与 Radiance 上游无隶属关系。

#!/bin/bash
# 停止 Radiance：先 SIGTERM（2 秒内正常退出就够），不退就 SIGKILL。
# 2026-12-11：1M 流式配置没有跨重启快照，所以不需要等 60 秒的落盘窗口；
# 这个脚本现在就是「直接掐」，给进游戏/Blender 腾显卡用。
set -u
if ! pgrep -f 'build-clang/bin/radiance' >/dev/null; then
  echo "radiance 没在跑"
  exit 0
fi
pkill -TERM -f 'build-clang/bin/radiance' 2>/dev/null
for i in $(seq 1 2); do
  pgrep -f 'build-clang/bin/radiance' >/dev/null || break
  sleep 1
done
if pgrep -f 'build-clang/bin/radiance' >/dev/null; then
  pkill -KILL -f 'build-clang/bin/radiance' 2>/dev/null
  sleep 1
  pgrep -f 'build-clang/bin/radiance' >/dev/null && { echo "仍在运行，放弃"; exit 1; }
  echo "已强制终止（SIGKILL）"
  exit 0
fi
echo "已停止"

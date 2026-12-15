#!/usr/bin/env bash
# rocr-backport.sh —— 给 ROCm 7.2.4 的 HSA runtime 打「WSL 空闲占两核」修复
# 上游：ROCm/rocm-systems 46558b7（ROCm/librocdxg#60，AsyncEventsLoop 轮询退避）
# 现象：任一进程碰过 GPU 后，空闲时两个线程各占 100% CPU（32 线程机器约 6%）。
# 用法：bash scripts/rocr-backport.sh
# 环境变量：
#   ROCM         ROCm 根目录           默认 /opt/rocm
#   ROCM_VER     ROCm 版本             默认 7.2.4
#   ROCR_SRC     rocm-systems 源码树    默认 /opt/rocr-src
#   ROCR_BUILD   构建目录               默认 /opt/rocr-build
#   ROCR_BACKUP  原库与已打补丁的库备份 默认 /opt/rocm-lib-backup
#   ROCR_PATCH   补丁文件               默认 <脚本目录>/rocr-7.2.4-asyncevents-backoff.patch
#   ROCR_FIX     0 = 跳过
#   ROCR_CLONE_TIMEOUT  clone / sparse 单步超时（秒，默认 300）
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROCM=${ROCM:-/opt/rocm}
ROCM_VER=${ROCM_VER:-7.2.4}
ROCR_SRC=${ROCR_SRC:-/opt/rocr-src}
ROCR_BUILD=${ROCR_BUILD:-/opt/rocr-build}
ROCR_BACKUP=${ROCR_BACKUP:-/opt/rocm-lib-backup}
ROCR_PATCH=${ROCR_PATCH:-$HERE/rocr-7.2.4-asyncevents-backoff.patch}
JOBS=${JOBS:-$(nproc)}
ROCR_CLONE_TIMEOUT=${ROCR_CLONE_TIMEOUT:-300}
TARGET_NAME=libhsa-runtime64.so.1.18.70204
[ "$(id -u)" = 0 ] && SUDO="" || SUDO="sudo"

say()  { printf '\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '   \033[32mok\033[0m   %s\n' "$*"; }
skip() { printf '   \033[36mskip\033[0m %s\n' "$*"; }
warn() { printf '   \033[33mwarn\033[0m %s\n' "$*"; }
die()  { printf '   \033[31mFAIL\033[0m %s\n' "$*" >&2; exit 1; }

[ "${ROCR_FIX:-1}" = "1" ] || { say "ROCr 空转 CPU 修复：跳过（ROCR_FIX=0）"; exit 0; }

say "ROCr 空转 CPU 修复（46558b7）"
[ -d "$ROCM" ] || die "找不到 ROCm 目录：$ROCM"
ver=$(cat "$ROCM/.info/version" 2>/dev/null || true)
if [ "$ver" != "$ROCM_VER" ]; then
    warn "ROCm 版本是 ${ver:-未知}，补丁只适配 $ROCM_VER，跳过"
    exit 0
fi
target=$(readlink -f "$ROCM/lib/libhsa-runtime64.so.1" 2>/dev/null || true)
if [ -z "$target" ]; then
    warn "找不到 $ROCM/lib/libhsa-runtime64.so.1，跳过"
    exit 0
fi
if [ "$(basename "$target")" != "$TARGET_NAME" ]; then
    warn "libhsa-runtime64 是 $(basename "$target")，补丁只适配 $TARGET_NAME，跳过"
    exit 0
fi
mkdir -p "$ROCR_BACKUP"
stamp="$ROCR_BACKUP/$TARGET_NAME.patched-46558b7"
orig_backup="$ROCR_BACKUP/$TARGET_NAME.orig"
if [ -f "$stamp" ] && cmp -s "$target" "$stamp"; then
    ok "已安装（$stamp）"
    exit 0
fi

# ---- 构建依赖 ----------------------------------------------------------
missing=""
for c in cmake git make g++; do
    command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
done
[ -f /usr/include/libelf.h ] || missing="$missing libelf-dev"
[ -f /usr/include/numa.h ] || missing="$missing libnuma-dev"
pkg-config --exists libdrm 2>/dev/null || missing="$missing pkg-config libdrm-dev"
if [ -n "$missing" ]; then
    if [ "${SKIP_PREREQS:-0}" = "1" ]; then
        die "缺 ROCr 构建依赖：$missing（SKIP_PREREQS=1 不自动安装）"
    fi
    say "安装 ROCr 构建依赖：$missing"
    $SUDO apt-get update -qq || die "apt update 失败"
    $SUDO apt-get install -y $missing >/dev/null || die "依赖安装失败：$missing"
fi

# ---- 源码（rocm-systems rocm-7.2.4 的 projects/rocr-runtime）------------
SRC=$ROCR_SRC/projects/rocr-runtime/runtime/hsa-runtime
if [ ! -f "$SRC/CMakeLists.txt" ]; then
    if [ -e "$ROCR_SRC" ] && [ -n "$(ls -A "$ROCR_SRC" 2>/dev/null)" ]; then
        die "$ROCR_SRC 存在但不是 rocm-systems 源码树；请清理或指定 ROCR_SRC"
    fi
    say "取 rocm-systems rocm-$ROCM_VER 源码（sparse）"
    fetched=0
    for base in "https://github.com" "https://ghfast.top/https://github.com" \
                "https://gh-proxy.com/https://github.com"; do
        rm -rf "$ROCR_SRC"
        if GIT_TERMINAL_PROMPT=0 timeout "$ROCR_CLONE_TIMEOUT" git clone --depth 1 --filter=blob:none --sparse \
                --branch "rocm-$ROCM_VER" "$base/ROCm/rocm-systems.git" "$ROCR_SRC" \
                >/tmp/rocr-clone.log 2>&1 \
            && timeout "$ROCR_CLONE_TIMEOUT" git -C "$ROCR_SRC" sparse-checkout set projects/rocr-runtime \
                >>/tmp/rocr-clone.log 2>&1; then
            fetched=1
            ok "源码 $ROCR_SRC（$base）"
            break
        fi
        warn "clone 失败：$base"
    done
    if [ "$fetched" != 1 ]; then
        rm -rf "$ROCR_SRC"
        die "ROCr 源码抓取失败（见 /tmp/rocr-clone.log）；离线时把 rocm-systems rocm-$ROCM_VER 的 projects/rocr-runtime 放到 $ROCR_SRC/projects/rocr-runtime 后重跑"
    fi
fi

# ---- 打补丁 ------------------------------------------------------------
rt="$SRC/core/runtime/runtime.cpp"
if grep -q 'core/util/poll_backoff.h' "$rt" 2>/dev/null && [ -f "$SRC/core/util/poll_backoff.h" ]; then
    skip "ROCr 源码已打补丁"
else
    if grep -rqI $'\r' "$ROCR_SRC/projects/rocr-runtime" 2>/dev/null; then
        grep -rlIZ $'\r' "$ROCR_SRC/projects/rocr-runtime" | xargs -0 -r sed -i 's/\r$//'
    fi
    patch -p1 --forward --batch -d "$ROCR_SRC" < "$ROCR_PATCH" >/tmp/rocr-patch.log 2>&1 \
        || { tail -20 /tmp/rocr-patch.log; die "ROCr 补丁打不上（见 /tmp/rocr-patch.log）"; }
    ok "ROCr 源码已打 46558b7 补丁"
fi

# ---- 编译 --------------------------------------------------------------
say "编译 ROCr（$JOBS 并行）"
cmake -S "$ROCR_SRC/projects/rocr-runtime" -B "$ROCR_BUILD" \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
    -DCMAKE_PREFIX_PATH="$ROCM" >/tmp/rocr-cmake.log 2>&1 \
    || { tail -20 /tmp/rocr-cmake.log; die "ROCr cmake 配置失败"; }
cmake --build "$ROCR_BUILD" -j "$JOBS" >/tmp/rocr-build.log 2>&1 \
    || { tail -30 /tmp/rocr-build.log; die "ROCr 编译失败（见 /tmp/rocr-build.log）"; }
built=$(ls -1 "$ROCR_BUILD"/rocr/lib/libhsa-runtime64.so.1.[0-9]* 2>/dev/null | head -1)
[ -n "$built" ] || die "找不到编好的 libhsa-runtime64.so.1.*"
ok "编好 $(basename "$built")"

# ---- 替换安装 ----------------------------------------------------------
if pgrep -f 'build-clang/bin/radiance' >/dev/null 2>&1; then
    warn "Radiance 正在运行：新库对已启动的进程不生效，重启后才会用上"
fi
[ -f "$orig_backup" ] || cp -p "$target" "$orig_backup"
cp -p "$built" "$stamp"
$SUDO install -m 0644 "$built" "$target"
$SUDO ldconfig
ok "已安装 $target"

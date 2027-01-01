#!/usr/bin/env bash
# 校验 dist/ 编译产物：文件存在、SHA256 一致、Image 版本串匹配、核心配置生效。
# 任一失败以非零状态退出。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/version.env"
DIST_DIR="${DIST_DIR:-$SCRIPT_DIR/dist}"
fail=0

ok()   { printf '[verify] OK   %s\n' "$*"; }
bad()  { printf '[verify] FAIL %s\n' "$*" >&2; fail=1; }

for f in Image .config SHA256SUMS; do
  if [ -f "$DIST_DIR/$f" ]; then ok "存在 dist/$f"; else bad "缺失 dist/$f"; fi
done
[ "$fail" = "0" ] || { echo "[verify] 产物不完整，先运行 build-match.sh" >&2; exit 1; }

if (cd "$DIST_DIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1); then
  ok "SHA256SUMS 校验通过"
else
  bad "SHA256SUMS 校验失败，产物可能损坏或被替换"
fi

if strings "$DIST_DIR/Image" | grep -qF "$TARGET_UNAME"; then
  ok "Image 版本串匹配 $TARGET_UNAME"
else
  bad "Image 版本串不含目标 $TARGET_UNAME"
fi

for cfg in CONFIG_KSU=y CONFIG_KPROBES=y CONFIG_OVERLAY_FS=y CONFIG_ARM64_4K_PAGES=y; do
  if grep -qxF "$cfg" "$DIST_DIR/.config"; then ok ".config 含 $cfg"; else bad ".config 缺少 $cfg"; fi
done
if grep -qxF "CONFIG_KSU_SUSFS=y" "$DIST_DIR/.config"; then
  ok ".config 含 CONFIG_KSU_SUSFS=y"
else
  bad ".config 缺少 CONFIG_KSU_SUSFS=y（若编译时关闭了 SUSFS 请忽略并重新确认）"
fi
if grep -Eqx 'CONFIG_(ZEROMOUNT|NOMOUNT)=y' "$DIST_DIR/.config"; then
  ok ".config 含 ZeroMount 驱动配置"
else
  bad ".config 缺少 CONFIG_ZEROMOUNT/CONFIG_NOMOUNT（若编译时关闭了 ZeroMount 请忽略并重新确认）"
fi

if [ "$fail" != "0" ]; then
  echo "[verify] 校验未通过，不要刷入" >&2
  exit 1
fi
echo "[verify] 全部校验通过。注意：这只证明产物与配置一致，不证明能在真机开机。"

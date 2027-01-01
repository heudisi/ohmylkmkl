#!/usr/bin/env bash
# pack_version=2027.01.02-6
# 校验 dist/ 编译产物：文件存在、SHA256 一致、Image 版本串匹配、核心配置生效。
# 任一失败以非零状态退出。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "$SCRIPT_DIR/version.env" ] || { printf '[verify] 错误：缺失身份文件 version.env，中止。请整包覆盖上传后重试。\n' >&2; exit 1; }
# shellcheck disable=SC1091
source "$SCRIPT_DIR/version.env"
DIST_DIR="${DIST_DIR:-$SCRIPT_DIR/dist}"
# manifest/SHA/.config 绑定所选 Image 同目录，不再按固定路径找第一个。
IMAGE_FILE="${IMAGE_FILE:-$DIST_DIR/Image}"
ARTIFACT_DIR="$(cd "$(dirname "$IMAGE_FILE")" 2>/dev/null && pwd || dirname "$IMAGE_FILE")"
# 全文件版本握手：本脚本 pack_version 必须与 version.env 一致（大写字段+小写标记），
# 且 dist/build-manifest.txt 的 pack_version/目标/项目指纹必须与当前包一致，
# 否则说明是新旧混搭或旧产物，拒绝继续。
PACK_VERSION_SELF="2027.01.02-6"
if [ "${PACK_VERSION:-}" != "$PACK_VERSION_SELF" ]; then
  printf '[verify] 错误：版本握手失败：本脚本 pack_version=%s，version.env PACK_VERSION=%s。仓库文件疑似混版，请整包覆盖上传后重试。\n' \
    "$PACK_VERSION_SELF" "${PACK_VERSION:-（缺失）}" >&2
  exit 1
fi
if ! grep -qxF "# pack_version=$PACK_VERSION_SELF" "$SCRIPT_DIR/version.env"; then
  printf '[verify] 错误：version.env 缺少小写标记 # pack_version=%s，疑似混版/旧版文件，中止。请整包覆盖上传后重试。\n' "$PACK_VERSION_SELF" >&2
  exit 1
fi
[ -f "$SCRIPT_DIR/selected.config" ] || { printf '[verify] 错误：缺失身份文件 selected.config，中止。请整包覆盖上传后重试。\n' >&2; exit 1; }
# 指纹规范化（与 build-match.sh/空间一致）：kernel_commit 截前 12 位；
# selected.config 身份哈希只按有效配置行计算（去注释/空行，按开关过滤/补齐）。
effective_selected_config_sha256() {
  local en_susfs="$1" en_zm="$2" line has_susfs=0 has_zm=0
  {
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        CONFIG_KSU_SUSFS=y)
          has_susfs=1
          [ "$en_susfs" = "1" ] && printf '%s\n' "$line"
          ;;
        CONFIG_ZEROMOUNT=y|CONFIG_NOMOUNT=y)
          has_zm=1
          [ "$en_zm" = "1" ] && printf '%s\n' "CONFIG_ZEROMOUNT=y"
          ;;
        CONFIG_*=*|'# CONFIG_'*' is not set')
          printf '%s\n' "$line"
          ;;
        *) ;;
      esac
    done < "$SCRIPT_DIR/selected.config"
    if [ "$en_susfs" = "1" ] && [ "$has_susfs" = "0" ]; then printf '%s\n' "CONFIG_KSU_SUSFS=y"; fi
    if [ "$en_zm" = "1" ] && [ "$has_zm" = "0" ]; then printf '%s\n' "CONFIG_ZEROMOUNT=y"; fi
  } | sha256sum | awk '{print $1}'
}
effective_selected_patches() {
  local patches="ksu-setup,kprobes,overlayfs,tmpfs-xattr,kmi-trim"
  [ "$1" = "1" ] && patches="$patches,susfs"
  [ "$2" = "1" ] && patches="$patches,zeromount-vfs"
  printf '%s' "$patches"
}
PROJECT_FINGERPRINT="$(printf '%s\n' \
  "pack_version=$PACK_VERSION_SELF" \
  "device_model=$DEVICE_MODEL" \
  "android_version=$ANDROID_VERSION" \
  "arch=$ARCH" \
  "page_size=$PAGE_SIZE" \
  "target_uname=$TARGET_UNAME" \
  "kernel_commit=${KERNEL_COMMIT:0:12}" \
  "kernelsu_version=$KERNELSU_VERSION" \
  "enable_susfs=1" \
  "enable_zeromount=1" \
  "susfs_version=$SUSFS_VERSION" \
  "susfs_branch=$SUSFS_BRANCH" \
  "selected_patches=$(effective_selected_patches 1 1)" \
  "selected_config_sha256=$(effective_selected_config_sha256 1 1)" | sha256sum | cut -c1-16)"
MANIFEST_FILE="$ARTIFACT_DIR/build-manifest.txt"
if [ ! -f "$MANIFEST_FILE" ]; then
  printf '[verify] 错误：所选 Image 同目录缺失 %s，无法核对产物身份（旧版产物或 manifest 与 Image 不在同一目录），中止。\n' "$MANIFEST_FILE" >&2
  exit 1
fi
manifest_get() { sed -nE "s/^$1=//p" "$MANIFEST_FILE" | head -n 1; }
MANIFEST_PACK_VERSION="$(manifest_get pack_version)"
MANIFEST_TARGET_UNAME="$(manifest_get target_uname)"
MANIFEST_PROJECT_FINGERPRINT="$(manifest_get project_fingerprint)"
MANIFEST_EFFECTIVE_FINGERPRINT="$(manifest_get effective_fingerprint)"
MANIFEST_OVERRIDDEN="$(manifest_get fingerprint_overridden)"
if [ "$MANIFEST_PACK_VERSION" != "$PACK_VERSION_SELF" ]; then
  printf '[verify] 错误：manifest pack_version=%s 与当前包 %s 不一致，旧产物拒绝使用，请用当前包重新编译。\n' \
    "${MANIFEST_PACK_VERSION:-（缺失）}" "$PACK_VERSION_SELF" >&2
  exit 1
fi
if [ "$MANIFEST_TARGET_UNAME" != "$TARGET_UNAME" ]; then
  printf '[verify] 错误：manifest 目标 %s 与 version.env 目标 %s 不一致，拒绝使用不匹配产物。\n' \
    "${MANIFEST_TARGET_UNAME:-（缺失）}" "$TARGET_UNAME" >&2
  exit 1
fi
if [ "$MANIFEST_PROJECT_FINGERPRINT" != "$PROJECT_FINGERPRINT" ]; then
  printf '[verify] 错误：manifest 项目指纹 %s 与当前包指纹 %s 不一致，产物不属于当前项目配置，拒绝使用。\n' \
    "${MANIFEST_PROJECT_FINGERPRINT:-（缺失）}" "$PROJECT_FINGERPRINT" >&2
  exit 1
fi
[ -n "$MANIFEST_EFFECTIVE_FINGERPRINT" ] || { printf '[verify] 错误：manifest 缺少有效构建指纹，中止。\n' >&2; exit 1; }
printf '[verify] OK   版本握手与 manifest 核对通过：pack_version=%s 指纹=%s 目标=%s\n' \
  "$PACK_VERSION_SELF" "$MANIFEST_EFFECTIVE_FINGERPRINT" "$TARGET_UNAME"
if [ "$MANIFEST_OVERRIDDEN" = "1" ]; then
  printf '[verify] 注意：该产物为覆盖构建（覆盖项：%s），按 manifest 实际开关校验配置。\n' "$(manifest_get overrides)"
fi
MANIFEST_ENABLE_SUSFS="$(manifest_get enable_susfs)"
MANIFEST_ENABLE_ZEROMOUNT="$(manifest_get enable_zeromount)"
fail=0

ok()   { printf '[verify] OK   %s\n' "$*"; }
bad()  { printf '[verify] FAIL %s\n' "$*" >&2; fail=1; }

for f in "$(basename "$IMAGE_FILE")" .config SHA256SUMS build-manifest.txt; do
  if [ -f "$ARTIFACT_DIR/$f" ]; then ok "存在 $ARTIFACT_DIR/$f"; else bad "缺失 $ARTIFACT_DIR/$f"; fi
done
[ "$fail" = "0" ] || { echo "[verify] 产物不完整，先运行 build-match.sh" >&2; exit 1; }

if (cd "$ARTIFACT_DIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1); then
  ok "SHA256SUMS 校验通过"
else
  bad "SHA256SUMS 校验失败，产物可能损坏或被替换"
fi

if strings "$IMAGE_FILE" | grep -qF "$TARGET_UNAME"; then
  ok "Image 版本串匹配 $TARGET_UNAME"
else
  bad "Image 版本串不含目标 $TARGET_UNAME"
fi

for cfg in CONFIG_KSU=y CONFIG_KPROBES=y CONFIG_OVERLAY_FS=y CONFIG_ARM64_4K_PAGES=y; do
  if grep -qxF "$cfg" "$ARTIFACT_DIR/.config"; then ok ".config 含 $cfg"; else bad ".config 缺少 $cfg"; fi
done
if [ "$MANIFEST_ENABLE_SUSFS" = "1" ]; then
  if grep -qxF "CONFIG_KSU_SUSFS=y" "$ARTIFACT_DIR/.config"; then
    ok ".config 含 CONFIG_KSU_SUSFS=y"
  else
    bad ".config 缺少 CONFIG_KSU_SUSFS=y，但 manifest 记录 enable_susfs=1"
  fi
else
  ok "manifest 记录 enable_susfs=${MANIFEST_ENABLE_SUSFS:-?}，跳过 SUSFS 配置校验"
fi
if [ "$MANIFEST_ENABLE_ZEROMOUNT" = "1" ]; then
  if grep -Eqx 'CONFIG_(ZEROMOUNT|NOMOUNT)=y' "$ARTIFACT_DIR/.config"; then
    ok ".config 含 ZeroMount 驱动配置"
  else
    bad ".config 缺少 CONFIG_ZEROMOUNT/CONFIG_NOMOUNT，但 manifest 记录 enable_zeromount=1"
  fi
else
  ok "manifest 记录 enable_zeromount=${MANIFEST_ENABLE_ZEROMOUNT:-?}，跳过 ZeroMount 配置校验"
fi

if [ "$fail" != "0" ]; then
  echo "[verify] 校验未通过，不要刷入" >&2
  exit 1
fi
echo "[verify] 全部校验通过。注意：这只证明产物与配置一致，不证明能在真机开机。"

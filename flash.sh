#!/usr/bin/env bash
# pack_version=2027.01.02-3
# 一加 16（PYB110）刷入脚本（默认只预演，不真刷）
# 真刷条件（缺一不可）：
#   1. FLASH_DRY_RUN=0
#   2. FLASH_CONFIRM=YES_I_UNDERSTAND
#   3. 设备通过 PYB110 + oplus + Android 17 + 6.18 内核四项 AND 校验
#   4. 待刷 boot.img 的 SHA256 能在 dist/SHA256SUMS 中查到且一致
#      （或显式提供 BOOT_SHA256 环境变量）
# 注意：build-match.sh 产出的是裸 Image，不能直接刷；BOOT_IMG 必须是
#       用原厂 boot 模板重打包好的 boot.img。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "$SCRIPT_DIR/version.env" ] || { printf '[flash] 错误：缺失身份文件 version.env，中止。请整包覆盖上传后重试。\n' >&2; exit 1; }
# shellcheck disable=SC1091
source "$SCRIPT_DIR/version.env"
DIST_DIR="${DIST_DIR:-$SCRIPT_DIR/dist}"
BOOT_IMG="${BOOT_IMG:-$DIST_DIR/boot.img}"
# 全文件版本握手：本脚本 pack_version 必须与 version.env 一致（大写字段+小写标记），
# 且 dist/build-manifest.txt 的 pack_version/目标/项目指纹必须与当前包一致，
# 否则说明是新旧混搭或旧产物，拒绝继续。
PACK_VERSION_SELF="2027.01.02-3"
if [ "${PACK_VERSION:-}" != "$PACK_VERSION_SELF" ]; then
  printf '[flash] 错误：版本握手失败：本脚本 pack_version=%s，version.env PACK_VERSION=%s。仓库文件疑似混版，请整包覆盖上传后重试。\n' \
    "$PACK_VERSION_SELF" "${PACK_VERSION:-（缺失）}" >&2
  exit 1
fi
if ! grep -qxF "# pack_version=$PACK_VERSION_SELF" "$SCRIPT_DIR/version.env"; then
  printf '[flash] 错误：version.env 缺少小写标记 # pack_version=%s，疑似混版/旧版文件，中止。请整包覆盖上传后重试。\n' "$PACK_VERSION_SELF" >&2
  exit 1
fi
[ -f "$SCRIPT_DIR/selected.config" ] || { printf '[flash] 错误：缺失身份文件 selected.config，中止。请整包覆盖上传后重试。\n' >&2; exit 1; }
SELECTED_CONFIG_SHA256="$(sha256sum "$SCRIPT_DIR/selected.config" | awk '{print $1}')"
PROJECT_FINGERPRINT="$(printf '%s\n' \
  "pack_version=$PACK_VERSION_SELF" \
  "device_model=$DEVICE_MODEL" \
  "android_version=$ANDROID_VERSION" \
  "arch=$ARCH" \
  "page_size=$PAGE_SIZE" \
  "target_uname=$TARGET_UNAME" \
  "kernel_commit=$KERNEL_COMMIT" \
  "kernelsu_version=$KERNELSU_VERSION" \
  "enable_susfs=1" \
  "enable_zeromount=1" \
  "susfs_version=$SUSFS_VERSION" \
  "susfs_branch=$SUSFS_BRANCH" \
  "selected_config_sha256=$SELECTED_CONFIG_SHA256" | sha256sum | cut -c1-16)"
MANIFEST_FILE="$DIST_DIR/build-manifest.txt"
if [ ! -f "$MANIFEST_FILE" ]; then
  printf '[flash] 错误：缺失 %s，无法核对产物身份（旧版产物或未完整编译），中止。\n' "$MANIFEST_FILE" >&2
  exit 1
fi
manifest_get() { sed -nE "s/^$1=//p" "$MANIFEST_FILE" | head -n 1; }
MANIFEST_PACK_VERSION="$(manifest_get pack_version)"
MANIFEST_TARGET_UNAME="$(manifest_get target_uname)"
MANIFEST_PROJECT_FINGERPRINT="$(manifest_get project_fingerprint)"
MANIFEST_EFFECTIVE_FINGERPRINT="$(manifest_get effective_fingerprint)"
MANIFEST_OVERRIDDEN="$(manifest_get fingerprint_overridden)"
if [ "$MANIFEST_PACK_VERSION" != "$PACK_VERSION_SELF" ]; then
  printf '[flash] 错误：manifest pack_version=%s 与当前包 %s 不一致，旧产物拒绝使用，请用当前包重新编译。\n' \
    "${MANIFEST_PACK_VERSION:-（缺失）}" "$PACK_VERSION_SELF" >&2
  exit 1
fi
if [ "$MANIFEST_TARGET_UNAME" != "$TARGET_UNAME" ]; then
  printf '[flash] 错误：manifest 目标 %s 与 version.env 目标 %s 不一致，拒绝使用不匹配产物。\n' \
    "${MANIFEST_TARGET_UNAME:-（缺失）}" "$TARGET_UNAME" >&2
  exit 1
fi
if [ "$MANIFEST_PROJECT_FINGERPRINT" != "$PROJECT_FINGERPRINT" ]; then
  printf '[flash] 错误：manifest 项目指纹 %s 与当前包指纹 %s 不一致，产物不属于当前项目配置，拒绝使用。\n' \
    "${MANIFEST_PROJECT_FINGERPRINT:-（缺失）}" "$PROJECT_FINGERPRINT" >&2
  exit 1
fi
[ -n "$MANIFEST_EFFECTIVE_FINGERPRINT" ] || { printf '[flash] 错误：manifest 缺少有效构建指纹，中止。\n' >&2; exit 1; }
if [ "$MANIFEST_OVERRIDDEN" = "1" ]; then
  printf '[flash] 警告：该产物为覆盖构建（有效指纹 %s != 项目指纹 %s，覆盖项：%s），确认这是你想要的配置再继续。\n' \
    "$MANIFEST_EFFECTIVE_FINGERPRINT" "$PROJECT_FINGERPRINT" "$(manifest_get overrides)"
fi
printf '[flash] 版本握手与 manifest 核对通过：pack_version=%s 指纹=%s 目标=%s\n' \
  "$PACK_VERSION_SELF" "$MANIFEST_EFFECTIVE_FINGERPRINT" "$TARGET_UNAME"
FLASH_DRY_RUN="${FLASH_DRY_RUN:-1}"
FLASH_CONFIRM="${FLASH_CONFIRM:-}"

log() { printf '[flash] %s\n' "$*"; }
die() { printf '[flash] 错误：%s\n' "$*" >&2; exit 1; }

# ---------- 镜像与 SHA 必验 ----------
[ -f "$BOOT_IMG" ] || die "找不到待刷镜像：$BOOT_IMG（dist/Image 是裸内核，需先用原厂 boot 模板重打包为 boot.img）"
img_size="$(stat -c %s "$BOOT_IMG")"
log "待刷镜像：$BOOT_IMG（${img_size} 字节）"

img_sha="$(sha256sum "$BOOT_IMG" | awk '{print $1}')"
expected_sha="${BOOT_SHA256:-}"
if [ -z "$expected_sha" ] && [ -f "$DIST_DIR/SHA256SUMS" ]; then
  expected_sha="$(awk -v n="$(basename "$BOOT_IMG")" '$2 == n || $2 == "*" n {print $1}' "$DIST_DIR/SHA256SUMS" | head -n 1)"
fi
[ -n "$expected_sha" ] || die "SHA256SUMS 中查不到 $(basename "$BOOT_IMG") 的记录，且未提供 BOOT_SHA256，拒绝刷入"
[ "$img_sha" = "$expected_sha" ] || die "镜像 SHA256 不一致：实际 $img_sha，期望 $expected_sha，拒绝刷入"
log "镜像 SHA256 校验通过"

# ---------- 设备选择（多设备必须锁定序列号） ----------
command -v adb >/dev/null 2>&1 || die "未找到 adb"
command -v fastboot >/dev/null 2>&1 || die "未找到 fastboot"

mapfile -t devices < <(adb devices | awk 'NR>1 && $2=="device" {print $1}')
serial="${ANDROID_SERIAL:-}"
if [ "${#devices[@]}" -eq 0 ]; then
  if [ "$FLASH_DRY_RUN" = "1" ]; then
    log "预演模式：未检测到设备，跳过设备校验，仅打印将要执行的步骤"
    log "将执行：adb reboot bootloader"
    log "将校验：fastboot getvar unlocked / current-slot / partition-size:boot_<slot>"
    log "将执行：fastboot flash boot_<slot> $BOOT_IMG && fastboot reboot"
    log "预演结束，未刷入任何分区"
    exit 0
  fi
  die "未检测到 adb 设备"
fi
if [ "${#devices[@]}" -gt 1 ] && [ -z "$serial" ]; then
  die "检测到多台设备（${devices[*]}），请用 ANDROID_SERIAL=<序列号> 锁定目标设备"
fi
[ -n "$serial" ] || serial="${devices[0]}"
log "目标设备序列号：$serial"
ADB=(adb -s "$serial")
FB=(fastboot -s "$serial")

# ---------- 机型 AND 校验 ----------
model="$("${ADB[@]}" shell getprop ro.product.model | tr -d '\r')"
brand="$("${ADB[@]}" shell getprop ro.product.brand | tr -d '\r')"
android_ver="$("${ADB[@]}" shell getprop ro.build.version.release | tr -d '\r')"
kernel_ver="$("${ADB[@]}" shell uname -r | tr -d '\r')"
log "设备信息：model=$model brand=$brand android=$android_ver kernel=$kernel_ver"

[ "$model" = "$DEVICE_MODEL" ] || die "机型不匹配：期望 $DEVICE_MODEL，实际 $model"
[ "$brand" = "$DEVICE_BRAND" ] || die "品牌不匹配：期望 $DEVICE_BRAND，实际 $brand"
[ "$android_ver" = "$ANDROID_VERSION" ] || die "Android 版本不匹配：期望 $ANDROID_VERSION，实际 $android_ver"
case "$kernel_ver" in
  6.18.*-android17-5-*-4k) ;;
  *) die "内核版本不匹配：期望 6.18.x-android17-5-...-4k，实际 $kernel_ver" ;;
esac
log "机型四项 AND 校验全部通过"

# ---------- 预演 / 真刷 ----------
if [ "$FLASH_DRY_RUN" = "1" ]; then
  log "预演模式（FLASH_DRY_RUN=1）：不重启、不刷入"
  log "将执行：adb -s $serial reboot bootloader"
  log "将校验：unlocked=yes、当前槽位、boot 分区大小 >= ${img_size}"
  log "将执行：fastboot -s $serial flash boot_<slot> $BOOT_IMG"
  log "真刷请运行：FLASH_DRY_RUN=0 FLASH_CONFIRM=YES_I_UNDERSTAND bash flash.sh"
  exit 0
fi
[ "$FLASH_CONFIRM" = "YES_I_UNDERSTAND" ] || die "真刷必须显式设置 FLASH_CONFIRM=YES_I_UNDERSTAND（刷前请确认原厂 boot/init_boot 已备份到电脑）"

log "重启到 bootloader"
"${ADB[@]}" reboot bootloader
"${FB[@]}" wait-for-device

unlocked="$("${FB[@]}" getvar unlocked 2>&1 | awk -F': ' '/unlocked:/{print $2}' | tr -d '\r')"
[ "$unlocked" = "yes" ] || die "bootloader 未解锁（unlocked=$unlocked），中止"
slot="$("${FB[@]}" getvar current-slot 2>&1 | awk -F': ' '/current-slot:/{print $2}' | tr -d '\r')"
case "$slot" in a|b) ;; *) die "无法确定当前槽位：$slot" ;; esac
part_size_hex="$("${FB[@]}" getvar "partition-size:boot_${slot}" 2>&1 | awk -F': ' '/partition-size/{print $2}' | tr -d '\r')"
part_size=$((16#${part_size_hex#0x}))
log "槽位 boot_${slot} 分区大小 ${part_size} 字节，镜像 ${img_size} 字节"
[ "$img_size" -le "$part_size" ] || die "镜像大于 boot_${slot} 分区，中止"

log "刷入 boot_${slot}"
"${FB[@]}" flash "boot_${slot}" "$BOOT_IMG"
log "刷入完成，重启设备"
"${FB[@]}" reboot
log "已重启。若无法开机，进 bootloader 用原厂 boot 备份刷回 boot_${slot}。"

#!/usr/bin/env bash
# pack_version=2027.01.02-7
# 一加 16（PYB110）GKI 内核编译脚本
# 目标：ACK android17-6.18 / 6.18.21 + KernelSU v3.3.2 内置 + SUSFS v2.4.0 社区移植
#       + ZeroMount VFS（包内 patches/60_zeromount-6.18.patch 为 6.12 上游补丁的 6.18 重写版）。
# 任一补丁应用不干净、任一选中配置未生效，立即中止，不产出半成品内核。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# 全文件版本握手：脚本自身版本必须与 version.env 的 PACK_VERSION 一致，
# 否则说明仓库文件是分批上传的混版，整包覆盖上传后再运行。
PACK_VERSION_SELF="2027.01.02-7"
# 本包补丁清单（selected.config）锁定哈希：改补丁清单必须从空间重新整包生成，
# 不允许手改 selected.config 后仍冒充本项目指纹。
EXPECTED_SELECTED_CONFIG_SHA256="78bdfba18b18cd09012c97515b4fb3f564ff32831eb2b5e63d5f6bbc6a13228f"

# 身份文件缺失直接中止（缺 version.env/selected.config 无法确认构建身份）。
for identity_file in version.env selected.config; do
  if [ ! -f "$SCRIPT_DIR/$identity_file" ]; then
    printf '[build-match] 错误：缺失身份文件 %s，无法确认构建身份，中止。请整包覆盖上传后重试。\n' "$identity_file" >&2
    exit 1
  fi
done

# 先捕获工作流/环境覆盖输入，再 source 锁定默认值；覆盖不冒充项目指纹，
# 有效构建指纹会按实际输入重算并写入 manifest（见下方指纹计算）。
OVERRIDE_TARGET_UNAME="${TARGET_UNAME:-}"
OVERRIDE_KERNEL_VERSION="${KERNEL_VERSION:-}"
OVERRIDE_KERNEL_COMMIT="${KERNEL_COMMIT:-}"
OVERRIDE_KERNEL_TAG="${KERNEL_TAG:-}"
OVERRIDE_KERNEL_RELEASE_BRANCH="${KERNEL_RELEASE_BRANCH:-}"
OVERRIDE_LOCALVERSION="${LOCALVERSION:-}"
OVERRIDE_KSU_VERSION="${KSU_VERSION:-${KERNELSU_VERSION:-}}"
OVERRIDE_SUSFS_VERSION="${SUSFS_VERSION:-}"
OVERRIDE_SUSFS_BRANCH="${SUSFS_BRANCH:-}"
OVERRIDE_SUSFS_COMMIT="${SUSFS_COMMIT:-}"
OVERRIDE_ZEROMOUNT_COMMIT="${ZEROMOUNT_COMMIT:-}"
OVERRIDE_ENABLE_SUSFS="${ENABLE_SUSFS:-}"
OVERRIDE_ENABLE_ZEROMOUNT="${ENABLE_ZEROMOUNT:-}"
SUSFS_COMMIT="$OVERRIDE_SUSFS_COMMIT"
ZEROMOUNT_COMMIT="$OVERRIDE_ZEROMOUNT_COMMIT"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/version.env"

if [ "${PACK_VERSION:-}" != "$PACK_VERSION_SELF" ]; then
  printf '[build-match] 错误：版本握手失败：build-match.sh pack_version=%s，version.env PACK_VERSION=%s。\n' \
    "$PACK_VERSION_SELF" "${PACK_VERSION:-（缺失）}" >&2
  printf '[build-match] 仓库文件疑似分批上传的混版，请把编译包整包覆盖上传（version.env、build-match.sh、.github/workflows/build-match.yml 同批）后重试。\n' >&2
  exit 1
fi
if ! grep -qxF "# pack_version=$PACK_VERSION_SELF" "$SCRIPT_DIR/version.env"; then
  printf '[build-match] 错误：version.env 缺少小写标记 # pack_version=%s，疑似混版/旧版文件，中止。请整包覆盖上传后重试。\n' "$PACK_VERSION_SELF" >&2
  exit 1
fi
SELECTED_CONFIG_SHA256="$(sha256sum "$SCRIPT_DIR/selected.config" | awk '{print $1}')"
if [ "$SELECTED_CONFIG_SHA256" != "$EXPECTED_SELECTED_CONFIG_SHA256" ]; then
  printf '[build-match] 错误：补丁清单 selected.config 已被修改（sha256=%s，锁定值=%s），中止。改补丁清单请在一加 16 空间重新生成并整包覆盖上传，不要手改后冒充本项目。\n' \
    "$SELECTED_CONFIG_SHA256" "$EXPECTED_SELECTED_CONFIG_SHA256" >&2
  exit 1
fi

# 项目锁定默认值（指纹基准）与实际输入（覆盖后）分开记录。
PROJECT_TARGET_UNAME="$TARGET_UNAME"
PROJECT_KERNEL_COMMIT="$KERNEL_COMMIT"
PROJECT_KERNELSU_VERSION="$KERNELSU_VERSION"
PROJECT_SUSFS_VERSION="$SUSFS_VERSION"
PROJECT_SUSFS_BRANCH="$SUSFS_BRANCH"
BUILD_OVERRIDES=""
note_override() { BUILD_OVERRIDES="${BUILD_OVERRIDES:+$BUILD_OVERRIDES,}$1=$2"; }
if [ -n "$OVERRIDE_TARGET_UNAME" ] && [ "$OVERRIDE_TARGET_UNAME" != "$TARGET_UNAME" ]; then
  TARGET_UNAME="$OVERRIDE_TARGET_UNAME"; note_override TARGET_UNAME "$TARGET_UNAME"
  # 目标版本串变了，LOCALVERSION 跟随派生，避免编出旧版本串冒充新目标。
  LOCALVERSION="-${TARGET_UNAME#*-}"
  KERNEL_VERSION="${TARGET_UNAME%%-*}"
fi
if [ -n "$OVERRIDE_KERNEL_VERSION" ] && [ "$OVERRIDE_KERNEL_VERSION" != "$KERNEL_VERSION" ]; then
  KERNEL_VERSION="$OVERRIDE_KERNEL_VERSION"; note_override KERNEL_VERSION "$KERNEL_VERSION"
fi
if [ -n "$OVERRIDE_KERNEL_COMMIT" ] && [ "$OVERRIDE_KERNEL_COMMIT" != "$KERNEL_COMMIT" ]; then
  KERNEL_COMMIT="$OVERRIDE_KERNEL_COMMIT"; note_override KERNEL_COMMIT "$KERNEL_COMMIT"
fi
KERNEL_TAG="${KERNEL_TAG:-}"
KERNEL_RELEASE_BRANCH="${KERNEL_RELEASE_BRANCH:-}"
if [ -n "$OVERRIDE_KERNEL_TAG" ] && [ "$OVERRIDE_KERNEL_TAG" != "$KERNEL_TAG" ]; then
  KERNEL_TAG="$OVERRIDE_KERNEL_TAG"; note_override KERNEL_TAG "$KERNEL_TAG"
fi
if [ -n "$OVERRIDE_KERNEL_RELEASE_BRANCH" ] && [ "$OVERRIDE_KERNEL_RELEASE_BRANCH" != "$KERNEL_RELEASE_BRANCH" ]; then
  KERNEL_RELEASE_BRANCH="$OVERRIDE_KERNEL_RELEASE_BRANCH"; note_override KERNEL_RELEASE_BRANCH "$KERNEL_RELEASE_BRANCH"
fi
# 源码实际获取方式（阶段 2 填写，写入 manifest）
KERNEL_SOURCE_METHOD="unknown"
KERNEL_SOURCE_REF="unknown"
if [ -n "$OVERRIDE_LOCALVERSION" ] && [ "$OVERRIDE_LOCALVERSION" != "$LOCALVERSION" ]; then
  LOCALVERSION="$OVERRIDE_LOCALVERSION"; note_override LOCALVERSION "$LOCALVERSION"
fi
if [ -n "$OVERRIDE_KSU_VERSION" ] && [ "$OVERRIDE_KSU_VERSION" != "$KERNELSU_VERSION" ]; then
  KERNELSU_VERSION="$OVERRIDE_KSU_VERSION"; note_override KSU_VERSION "$KERNELSU_VERSION"
fi
if [ -n "$OVERRIDE_SUSFS_VERSION" ] && [ "$OVERRIDE_SUSFS_VERSION" != "$SUSFS_VERSION" ]; then
  SUSFS_VERSION="$OVERRIDE_SUSFS_VERSION"; note_override SUSFS_VERSION "$SUSFS_VERSION"
fi
if [ -n "$OVERRIDE_SUSFS_BRANCH" ] && [ "$OVERRIDE_SUSFS_BRANCH" != "$SUSFS_BRANCH" ]; then
  SUSFS_BRANCH="$OVERRIDE_SUSFS_BRANCH"; note_override SUSFS_BRANCH "$SUSFS_BRANCH"
fi
[ -n "$SUSFS_COMMIT" ] && note_override SUSFS_COMMIT "$SUSFS_COMMIT"
[ -n "$ZEROMOUNT_COMMIT" ] && note_override ZEROMOUNT_COMMIT "$ZEROMOUNT_COMMIT"

ENABLE_SUSFS="${OVERRIDE_ENABLE_SUSFS:-1}"
ENABLE_ZEROMOUNT="${OVERRIDE_ENABLE_ZEROMOUNT:-1}"
[ "$ENABLE_SUSFS" != "1" ] && note_override ENABLE_SUSFS "$ENABLE_SUSFS"
[ "$ENABLE_ZEROMOUNT" != "1" ] && note_override ENABLE_ZEROMOUNT "$ENABLE_ZEROMOUNT"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"

# 全程日志 tee 到脚本目录 build.log（与 GitHub Actions 工作流上传路径一致）。
BUILD_LOG="${BUILD_LOG:-$SCRIPT_DIR/build.log}"
: > "$BUILD_LOG"
exec > >(tee -a "$BUILD_LOG") 2>&1
WORK_DIR="${WORK_DIR:-$SCRIPT_DIR/work}"
DIST_DIR="${DIST_DIR:-$SCRIPT_DIR/dist}"
# 预检产物与完整编译产物隔离：预检写 dist-preflight/，不触碰 dist/ 旧产物；
# 完整编译产出前把旧 dist/ 整体移走为 dist-prev/，SHA256SUMS 只列本次产物。
DIST_PREFLIGHT_DIR="${DIST_PREFLIGHT_DIR:-${DIST_DIR}-preflight}"
DIST_PREV_DIR="${DIST_PREV_DIR:-${DIST_DIR}-prev}"
COMMON_DIR="$WORK_DIR/common"
KSU_DIR="$WORK_DIR/KernelSU"
SUSFS_DIR="$WORK_DIR/susfs4ksu"
ZM_DIR="$WORK_DIR/Super-Builders"
OUT_DIR="$WORK_DIR/out"

log() { printf '[build-match] %s\n' "$*"; }
die() { printf '[build-match] 错误：%s\n' "$*" >&2; exit 1; }
stage() { printf '\n[阶段 %s/6] %s\n' "$1" "$2"; }

case "$ENABLE_SUSFS" in 0|1) ;; *) die "ENABLE_SUSFS 只能是 0 或 1，当前为 $ENABLE_SUSFS" ;; esac
case "$ENABLE_ZEROMOUNT" in 0|1) ;; *) die "ENABLE_ZEROMOUNT 只能是 0 或 1，当前为 $ENABLE_ZEROMOUNT" ;; esac
case "$PREFLIGHT_ONLY" in 0|1) ;; *) die "PREFLIGHT_ONLY 只能是 0 或 1，当前为 $PREFLIGHT_ONLY" ;; esac
if [ "$PREFLIGHT_ONLY" = "1" ]; then
  log "快速预检模式（PREFLIGHT_ONLY=1）：只验源码锁定、补丁应用与配置生效，不做完整编译"
fi
if [ "$ENABLE_ZEROMOUNT" = "1" ] && [ "$ENABLE_SUSFS" != "1" ]; then
  die "ZeroMount 依赖 SUSFS：ENABLE_ZEROMOUNT=1 时必须同时 ENABLE_SUSFS=1"
fi

# ---------- 有效构建指纹（规范化） ----------
# 项目指纹按锁定默认值计算；有效指纹按实际输入（含工作流/环境覆盖）重算。
# 规范化规则（与一加 16 空间一致，覆盖产物在空间对齐开关后指纹相等）：
#   - kernel_commit 统一截前 12 位（短/全哈希等价）；
#   - selected.config 身份哈希只按有效配置行计算：去掉注释与空行，
#     按 SUSFS/ZeroMount 开关过滤对应行，开关开启但缺行时补齐；
#   - 补丁清单按有效开关生成（见 effective_selected_patches）。
# 两者不一致说明本次是覆盖构建，manifest 会如实记录，不冒充项目指纹。
effective_selected_config_sha256() {
  # 参数：enable_susfs enable_zeromount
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
          # ZeroMount 配置名规范化为 CONFIG_ZEROMOUNT，与补丁实际符号无关。
          [ "$en_zm" = "1" ] && printf '%s\n' "CONFIG_ZEROMOUNT=y"
          ;;
        CONFIG_*=*|'# CONFIG_'*' is not set')
          printf '%s\n' "$line"
          ;;
        *)
          # 注释与空行不参与身份哈希。
          ;;
      esac
    done < "$SCRIPT_DIR/selected.config"
    # 开关开启但清单缺行时补齐，保证有效片段完整。
    if [ "$en_susfs" = "1" ] && [ "$has_susfs" = "0" ]; then printf '%s\n' "CONFIG_KSU_SUSFS=y"; fi
    if [ "$en_zm" = "1" ] && [ "$has_zm" = "0" ]; then printf '%s\n' "CONFIG_ZEROMOUNT=y"; fi
  } | sha256sum | awk '{print $1}'
}
effective_selected_patches() {
  # 参数：enable_susfs enable_zeromount；补丁清单按有效开关生成。
  local patches="ksu-setup,kprobes,overlayfs,tmpfs-xattr,kmi-trim"
  [ "$1" = "1" ] && patches="$patches,susfs"
  [ "$2" = "1" ] && patches="$patches,zeromount-vfs"
  printf '%s' "$patches"
}
compute_fingerprint() {
  # 参数：target_uname kernel_commit kernelsu_version enable_susfs enable_zeromount susfs_version susfs_branch
  local kernel_commit_norm="${2:0:12}"
  local eff_config_sha
  eff_config_sha="$(effective_selected_config_sha256 "$4" "$5")"
  printf '%s\n' \
    "pack_version=$PACK_VERSION_SELF" \
    "device_model=$DEVICE_MODEL" \
    "android_version=$ANDROID_VERSION" \
    "arch=$ARCH" \
    "page_size=$PAGE_SIZE" \
    "target_uname=$1" \
    "kernel_commit=$kernel_commit_norm" \
    "kernelsu_version=$3" \
    "enable_susfs=$4" \
    "enable_zeromount=$5" \
    "susfs_version=$6" \
    "susfs_branch=$7" \
    "selected_patches=$(effective_selected_patches "$4" "$5")" \
    "selected_config_sha256=$eff_config_sha" | sha256sum | cut -c1-16
}
PROJECT_FINGERPRINT="$(compute_fingerprint "$PROJECT_TARGET_UNAME" "$PROJECT_KERNEL_COMMIT" \
  "$PROJECT_KERNELSU_VERSION" 1 1 "$PROJECT_SUSFS_VERSION" "$PROJECT_SUSFS_BRANCH")"
EFFECTIVE_FINGERPRINT="$(compute_fingerprint "$TARGET_UNAME" "$KERNEL_COMMIT" \
  "$KERNELSU_VERSION" "$ENABLE_SUSFS" "$ENABLE_ZEROMOUNT" "$SUSFS_VERSION" "$SUSFS_BRANCH")"
BUILD_FINGERPRINT="$EFFECTIVE_FINGERPRINT"
if [ "$EFFECTIVE_FINGERPRINT" != "$PROJECT_FINGERPRINT" ]; then
  FINGERPRINT_OVERRIDDEN=1
  log "警告：本次为覆盖构建（覆盖项：${BUILD_OVERRIDES:-无}），有效指纹 $EFFECTIVE_FINGERPRINT != 项目指纹 $PROJECT_FINGERPRINT，产物不冒充项目默认配置"
else
  FINGERPRINT_OVERRIDDEN=0
  if [ -n "$BUILD_OVERRIDES" ]; then
    log "构建指纹：项目指纹=$PROJECT_FINGERPRINT 有效指纹=$EFFECTIVE_FINGERPRINT（覆盖项 $BUILD_OVERRIDES 经规范化后与项目等价，如短/全哈希）"
  else
    log "构建指纹：项目指纹=$PROJECT_FINGERPRINT 有效指纹=$EFFECTIVE_FINGERPRINT（无覆盖）"
  fi
fi

# manifest 记录全部实际输入，供空间导入核对与 flash.sh/verify.sh 握手校验。
write_manifest() {
  local dest="$1" result="$2"
  {
    echo "pack_version=$PACK_VERSION_SELF"
    echo "project_fingerprint=$PROJECT_FINGERPRINT"
    echo "effective_fingerprint=$EFFECTIVE_FINGERPRINT"
    echo "build_fingerprint=$BUILD_FINGERPRINT"
    echo "fingerprint_overridden=$FINGERPRINT_OVERRIDDEN"
    echo "overrides=${BUILD_OVERRIDES:-none}"
    echo "device_model=$DEVICE_MODEL"
    echo "device_brand=$DEVICE_BRAND"
    echo "android_version=$ANDROID_VERSION"
    echo "arch=$ARCH"
    echo "page_size=$PAGE_SIZE"
    echo "target_uname=$TARGET_UNAME"
    echo "kernel_version=$KERNEL_VERSION"
    echo "kernel_branch=$KERNEL_BRANCH"
    echo "kernel_commit_requested=$KERNEL_COMMIT"
    echo "kernel_commit_resolved=$(git -C "$COMMON_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "kernel_tag=${KERNEL_TAG:-none}"
    echo "kernel_release_branch=${KERNEL_RELEASE_BRANCH:-none}"
    echo "kernel_source_method=${KERNEL_SOURCE_METHOD:-unknown}"
    echo "kernel_source_ref=${KERNEL_SOURCE_REF:-unknown}"
    echo "kernel_head=$(git -C "$COMMON_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "localversion=$LOCALVERSION"
    echo "kernelsu_version=$KERNELSU_VERSION"
    echo "kernelsu_commit_resolved=$(git -C "$KSU_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "enable_susfs=$ENABLE_SUSFS"
    echo "susfs_version=$SUSFS_VERSION"
    echo "susfs_branch=$SUSFS_BRANCH"
    echo "susfs_commit_requested=${SUSFS_COMMIT:-none}"
    echo "susfs_commit_resolved=$(git -C "$SUSFS_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "enable_zeromount=$ENABLE_ZEROMOUNT"
    echo "zeromount_commit_requested=${ZEROMOUNT_COMMIT:-none}"
    echo "zeromount_commit_resolved=$(git -C "$ZM_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "zeromount_symbol=${zm_symbol:-unknown}"
    echo "selected_config_sha256=$SELECTED_CONFIG_SHA256"
    echo "effective_selected_config_sha256=$(effective_selected_config_sha256 "$ENABLE_SUSFS" "$ENABLE_ZEROMOUNT")"
    echo "selected_patches=$(effective_selected_patches "$ENABLE_SUSFS" "$ENABLE_ZEROMOUNT")"
    echo "kernel_commit_normalized=${KERNEL_COMMIT:0:12}"
    echo "kernelsu_commit_expected_prefix=${KERNELSU_COMMIT_PREFIX:-none}"
    echo "preflight_only=$PREFLIGHT_ONLY"
    echo "result=$result"
    echo "build_time_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$dest"
}

# ---------- 阶段 1：预检工具链与磁盘 ----------
stage 1 "预检工具链与磁盘空间"
missing=()
for tool in git make clang ld.lld llvm-ar llvm-nm llvm-objcopy llvm-strip \
            python3 patch flex bison bc openssl sha256sum strings; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [ "${#missing[@]}" -gt 0 ]; then
  die "缺少工具：${missing[*]}。Ubuntu/Debian 可安装：clang lld llvm flex bison bc libssl-dev libelf-dev dwarves python3 patch git make"
fi
clang_version_line="$(clang --version | head -n 1)"
log "clang: $clang_version_line"
clang_major="$(printf '%s' "$clang_version_line" | sed -nE 's/.*clang version ([0-9]+).*/\1/p')"
if [ -z "$clang_major" ]; then
  die "无法解析 clang 版本（输出：$clang_version_line），请安装 clang-20 后重试：sudo apt-get install -y clang-20 lld-20 llvm-20"
fi
if [ "$clang_major" -lt 19 ]; then
  die "clang 版本过低：当前主版本 $clang_major，ACK android17-6.18 需要 clang 19 或更高。请安装 clang-20 并设为默认 clang 后重试：sudo apt-get install -y clang-20 lld-20 llvm-20（GitHub Actions 工作流会自动安装 clang-20）"
fi
log "clang 主版本 $clang_major，满足 >=19 要求"

# LLVM 工具链混版本硬校验：clang/ld.lld/llvm-ar/llvm-objcopy 主版本必须一致，
# 混版本会在链接期才失败，预检阶段直接中止（不再只警告）。
tool_major() {
  local tool="$1" out ver
  out="$("$tool" --version 2>&1 | head -n 5)"
  ver="$(printf '%s\n' "$out" | grep -Eo '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n 1)"
  [ -n "$ver" ] || return 1
  printf '%s' "${ver%%.*}"
}
for llvm_tool in ld.lld llvm-ar llvm-objcopy; do
  if ! llvm_major="$(tool_major "$llvm_tool")"; then
    die "无法解析 $llvm_tool 版本，请安装与 clang 同主版本的工具链：sudo apt-get install -y clang-20 lld-20 llvm-20"
  fi
  log "$llvm_tool 主版本 $llvm_major"
  if [ "$llvm_major" != "$clang_major" ]; then
    die "LLVM 工具链混版本：clang 主版本 $clang_major，但 $llvm_tool 主版本 $llvm_major。混版本会在链接期失败，中止。请统一安装同一主版本：sudo apt-get install -y clang-20 lld-20 llvm-20 并设为默认（GitHub Actions 工作流会自动安装 clang-20 全套）"
  fi
done
log "LLVM 工具链主版本一致（均为 $clang_major）"

mkdir -p "$WORK_DIR"
if [ "$PREFLIGHT_ONLY" = "1" ]; then
  mkdir -p "$DIST_PREFLIGHT_DIR"
  log "预检产物目录：$DIST_PREFLIGHT_DIR（不触碰 $DIST_DIR 旧产物）"
fi
avail_kb="$(df -Pk "$WORK_DIR" | awk 'NR==2 {print $4}')"
avail_gb=$((avail_kb / 1024 / 1024))
log "工作目录可用磁盘约 ${avail_gb} GB"
if [ "$avail_gb" -lt 25 ]; then
  die "磁盘空间不足：至少需要约 25 GB（源码 + 编译产物），当前约 ${avail_gb} GB"
fi
if [ "$avail_gb" -lt 50 ]; then
  log "警告：磁盘不足 50 GB，完整克隆与编译可能中途失败，建议预留 60 GB 以上"
fi

# 并行数按内存封顶：每并行任务约预留 2 GB，避免小内存机器 OOM。
mem_gb="$(awk '/^MemTotal:/ {printf "%d", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo 8)"
cpu_n="$(nproc 2>/dev/null || echo 4)"
mem_cap=$((mem_gb / 2)); [ "$mem_cap" -lt 1 ] && mem_cap=1
JOBS="${JOBS:-$cpu_n}"
case "$JOBS" in ''|*[!0-9]*) die "JOBS 必须是正整数，当前为 $JOBS" ;; esac
if [ "$JOBS" -gt "$mem_cap" ]; then JOBS="$mem_cap"; fi
if [ "$JOBS" -gt 16 ]; then JOBS=16; fi
if [ "$JOBS" -lt 1 ]; then JOBS=1; fi
log "内存约 ${mem_gb} GB，CPU ${cpu_n} 核，编译并行数 JOBS=${JOBS}"

# ---------- 源码获取：先清脏树，再切换版本 ----------
# 已有仓库先 reset/clean 再 checkout，避免上一轮补丁残留导致切换失败或串版。
clean_tree() {
  local dir="$1"
  if [ -d "$dir/.git" ]; then
    log "清理已有源码树：$dir"
    git -C "$dir" reset --hard >/dev/null
    git -C "$dir" clean -fdx >/dev/null
  fi
}

clone_or_update() {
  local repo="$1" dir="$2" branch="$3"
  if [ -d "$dir/.git" ]; then
    clean_tree "$dir"
    git -C "$dir" fetch --tags origin "$branch"
    git -C "$dir" checkout -f "origin/$branch" >/dev/null 2>&1 || git -C "$dir" checkout -f "$branch"
  else
    git clone --branch "$branch" --single-branch --filter=blob:none "$repo" "$dir"
  fi
}

stage 2 "获取源码并校验锁定提交（ACK 标签 ${KERNEL_TAG:-无} / $KERNEL_COMMIT，KernelSU $KERNELSU_VERSION）"

# 校验当前 COMMON_DIR 的 HEAD 前缀与 Makefile 版本是否与锁定值一致。
verify_kernel_checkout() {
  local head kver
  head="$(git -C "$COMMON_DIR" rev-parse HEAD 2>/dev/null || true)"
  [ -n "$head" ] || return 1
  case "$head" in
    "${KERNEL_COMMIT:0:12}"*) ;;
    *) log "HEAD 前缀不匹配：期望 ${KERNEL_COMMIT:0:12}，实际 $head"; return 1 ;;
  esac
  [ -f "$COMMON_DIR/Makefile" ] || { log "源码树缺 Makefile"; return 1; }
  kver="$(awk -F' *= *' '/^VERSION =/{v=$2} /^PATCHLEVEL =/{p=$2} /^SUBLEVEL =/{s=$2} END{printf "%s.%s.%s", v, p, s}' "$COMMON_DIR/Makefile")"
  if [ "$kver" != "$KERNEL_VERSION" ]; then
    log "Makefile 版本不匹配：期望 $KERNEL_VERSION，实际 $kver"
    return 1
  fi
  log "源码校验通过：HEAD=$head，Makefile 版本 $kver"
  return 0
}

# 优先按发布标签拉取：锁定提交 5489049a8442 不在 android17-6.18 主分支
# 历史中，而是发布分支 android17-6.18-2026-06 的 r73 标签
# android17-6.18-2026-06_r73。按标签 depth=1 拉取后校验 HEAD 前缀
# 与 Makefile 版本；任一步失败返回非零，由调用方回退主分支 + SHA 路径。
fetch_kernel_by_tag() {
  [ -n "${KERNEL_TAG:-}" ] || { log "未配置 KERNEL_TAG，跳过标签拉取"; return 1; }
  log "优先按发布标签拉取 ACK 源码：$KERNEL_TAG（发布分支 ${KERNEL_RELEASE_BRANCH:-未知}，锁定提交 $KERNEL_COMMIT）"
  if [ -d "$COMMON_DIR/.git" ]; then
    clean_tree "$COMMON_DIR"
    if ! git -C "$COMMON_DIR" fetch --depth=1 origin "refs/tags/$KERNEL_TAG:refs/tags/$KERNEL_TAG"; then
      log "按标签 fetch 失败：$KERNEL_TAG"
      return 1
    fi
    if ! git -C "$COMMON_DIR" checkout -f "$KERNEL_TAG"; then
      log "checkout 标签失败：$KERNEL_TAG"
      return 1
    fi
  else
    if ! git clone --branch "$KERNEL_TAG" --depth 1 --single-branch --filter=blob:none "$KERNEL_REPO" "$COMMON_DIR"; then
      log "按标签 clone 失败：$KERNEL_TAG"
      return 1
    fi
  fi
  verify_kernel_checkout
}

if fetch_kernel_by_tag; then
  KERNEL_SOURCE_METHOD="tag"
  KERNEL_SOURCE_REF="$KERNEL_TAG"
  log "已按发布标签获取源码：$KERNEL_TAG"
else
  log "标签拉取未成功，回退原路径：主分支 $KERNEL_BRANCH + 锁定提交 $KERNEL_COMMIT"
  # 标签浅克隆失败可能留下浅仓库/残缺目录：浅仓库无法可靠走分支历史查找，
  # 移除后按原路径完整克隆；已有完整仓库则保留复用。
  if [ -d "$COMMON_DIR" ] && [ ! -d "$COMMON_DIR/.git" ]; then
    log "移除残缺源码目录后重新克隆：$COMMON_DIR"
    rm -rf "$COMMON_DIR"
  elif [ -d "$COMMON_DIR/.git" ] && [ "$(git -C "$COMMON_DIR" rev-parse --is-shallow-repository 2>/dev/null || echo false)" = "true" ]; then
    log "移除标签浅克隆后按主分支重新克隆：$COMMON_DIR"
    rm -rf "$COMMON_DIR"
  fi
  clone_or_update "$KERNEL_REPO" "$COMMON_DIR" "$KERNEL_BRANCH"
  if git -C "$COMMON_DIR" rev-parse --verify --quiet "${KERNEL_COMMIT}^{commit}" >/dev/null; then
    git -C "$COMMON_DIR" checkout -f "$KERNEL_COMMIT"
  else
    log "本地未找到锁定提交，尝试按短哈希在分支历史中查找"
    found="$(git -C "$COMMON_DIR" rev-list "origin/$KERNEL_BRANCH" 2>/dev/null | grep -m1 "^$KERNEL_COMMIT" || true)"
    if [ -z "$found" ]; then
      log "分支历史中未找到 $KERNEL_COMMIT，尝试按 SHA 拉取"
      if git -C "$COMMON_DIR" fetch origin "$KERNEL_COMMIT" 2>/dev/null; then
        found="$(git -C "$COMMON_DIR" rev-parse FETCH_HEAD)"
      fi
    fi
    [ -n "$found" ] || die "标签 ${KERNEL_TAG:-（未配置）} 拉取失败，且在 $KERNEL_BRANCH 分支中找不到锁定提交 $KERNEL_COMMIT、按 SHA 拉取也失败，无法保证与原厂 6.18.21 完全匹配，中止"
    git -C "$COMMON_DIR" checkout -f "$found"
  fi
  verify_kernel_checkout || die "回退路径源码校验失败：HEAD 前缀或 Makefile 版本与锁定值（$KERNEL_COMMIT / $KERNEL_VERSION）不一致，中止"
  KERNEL_SOURCE_METHOD="branch+sha"
  KERNEL_SOURCE_REF="$KERNEL_BRANCH@$KERNEL_COMMIT"
fi
clean_tree "$COMMON_DIR"
# clean_tree 只清工作区不移 HEAD；清理后复核，防止残留补丁串版。
verify_kernel_checkout || die "清理源码树后校验失败，中止"

# SUSFS 组合锁定（真实预检运行 #2 已证实）：SUSFS 社区移植分支
# gki-android17-6.18 已同步到 KernelSU main 提交 3881342（2026-12-31），
# 其 10 号补丁针对该提交生成，对 v3.3.2 标签（fdd2012b，2026-12-12）
# dry-run 无法干净应用。因此 SUSFS 开启且未覆盖 KernelSU 版本时，
# KernelSU 锁定到 SUSFS 同步提交；SUSFS 关闭时仍用 v3.3.2 标签。
KSU_TARGET_REF="$KERNELSU_VERSION"
KSU_EXPECTED_HEAD_PREFIX="${KERNELSU_COMMIT_PREFIX:-fdd2012b}"
if [ "$ENABLE_SUSFS" = "1" ] && [ -z "$OVERRIDE_KSU_VERSION" ]; then
  KSU_TARGET_REF="${KERNELSU_SUSFS_COMMIT:-388134249f2d48c55478b9531755d6c87ce60047}"
  KSU_EXPECTED_HEAD_PREFIX="$KSU_TARGET_REF"
  log "SUSFS 已开启：KernelSU 锁定到 SUSFS 同步提交 $KSU_TARGET_REF（10 号补丁针对此提交，非 v3.3.2 标签）"
fi
log "获取 KernelSU $KSU_TARGET_REF"
if [ -d "$KSU_DIR/.git" ]; then
  clean_tree "$KSU_DIR"
  git -C "$KSU_DIR" fetch --tags origin
  git -C "$KSU_DIR" fetch origin "$KSU_TARGET_REF" || die "拉取 KernelSU 目标 $KSU_TARGET_REF 失败，中止"
  git -C "$KSU_DIR" checkout -f FETCH_HEAD
else
  git clone --depth 1 "$KERNELSU_REPO" "$KSU_DIR"
  git -C "$KSU_DIR" fetch origin "$KSU_TARGET_REF" || die "拉取 KernelSU 目标 $KSU_TARGET_REF 失败，中止"
  git -C "$KSU_DIR" checkout -f FETCH_HEAD
fi
clean_tree "$KSU_DIR"
ksu_head="$(git -C "$KSU_DIR" rev-parse HEAD)"
log "KernelSU HEAD：$ksu_head"
if [ -z "$OVERRIDE_KSU_VERSION" ]; then
  case "$ksu_head" in
    "$KSU_EXPECTED_HEAD_PREFIX"*)
      log "KernelSU 提交钉校验通过：HEAD 前缀 $KSU_EXPECTED_HEAD_PREFIX"
      ;;
    *)
      die "KernelSU 提交钉校验失败：期望 HEAD 前缀 $KSU_EXPECTED_HEAD_PREFIX，实际 $ksu_head。中止"
      ;;
  esac
else
  log "警告：KernelSU 版本被覆盖为 $KERNELSU_VERSION，提交钉不适用，未校验提交"
fi

# ---------- 阶段 3：SUSFS / ZeroMount 补丁（SUSFS 先于 ZeroMount，遵循上游 50 → 60 顺序） ----------
stage 3 "应用 SUSFS / ZeroMount 补丁（应用不干净立即中止）"
apply_patch_strict() {
  local dir="$1" patch_file="$2" label="$3"
  log "应用补丁：$label（$(basename "$patch_file")）"
  local dry_out
  if ! dry_out="$(cd "$dir" && patch -p1 --dry-run --fuzz=0 --batch < "$patch_file" 2>&1)"; then
    log "$label 补丁 dry-run 拒绝详情（失败文件与 hunk）："
    printf '%s\n' "$dry_out" | grep -E '^(checking file|Hunk .* FAILED|.*out of .* hunks? FAILED|patching file|Reversed|Skipping patch)' >&2 || printf '%s\n' "$dry_out" | tail -n 50 >&2
    die "$label 补丁无法干净应用（dry-run 失败，详情见上），中止，不产出半成品内核：$patch_file"
  fi
  (cd "$dir" && patch -p1 --fuzz=0 --batch < "$patch_file" >/dev/null)
  if find "$dir" -name '*.rej' -print -quit | grep -q .; then
    find "$dir" -name '*.rej' >&2
    die "$label 补丁产生 .rej 拒绝文件（见上），中止"
  fi
}

if [ "$ENABLE_SUSFS" = "1" ]; then
  log "获取 SUSFS $SUSFS_VERSION 社区移植（$SUSFS_BRANCH）"
  clone_or_update "$SUSFS_REPO" "$SUSFS_DIR" "$SUSFS_BRANCH"
  # SUSFS 钉死与 KernelSU 3881342 同步的提交，避免分支浮动导致 10 号补丁再次错位。
  SUSFS_EFFECTIVE_COMMIT="${SUSFS_COMMIT:-${SUSFS_COMMIT_PIN:-4018fb4a9c9698b5ae616d638a817799fec70f7d}}"
  git -C "$SUSFS_DIR" fetch origin "$SUSFS_EFFECTIVE_COMMIT" || die "按 SHA 拉取 SUSFS 提交 $SUSFS_EFFECTIVE_COMMIT 失败，中止"
  git -C "$SUSFS_DIR" checkout -f FETCH_HEAD
  log "SUSFS HEAD：$(git -C "$SUSFS_DIR" rev-parse HEAD)"
  clean_tree "$SUSFS_DIR"

  susfs_50="$(find "$SUSFS_DIR/kernel_patches" -maxdepth 1 -name '50_add_susfs_in_gki-android17-6.18.patch' -print -quit)"
  if [ -z "$susfs_50" ]; then
    susfs_50="$(find "$SUSFS_DIR/kernel_patches" -maxdepth 1 -name '50_add_susfs*.patch' -print -quit)"
  fi
  [ -n "$susfs_50" ] || die "SUSFS 仓库中找不到 50 号内核补丁，中止"
  susfs_10="$(find "$SUSFS_DIR/kernel_patches" -name '10_enable_susfs_for_ksu.patch' -print -quit)"
  [ -n "$susfs_10" ] || die "SUSFS 仓库中找不到 10 号 KernelSU 补丁，中止"

  # SUSFS 新增源文件与头文件
  if [ -d "$SUSFS_DIR/kernel_patches/fs" ]; then
    cp -a "$SUSFS_DIR/kernel_patches/fs/." "$COMMON_DIR/fs/"
  fi
  if [ -d "$SUSFS_DIR/kernel_patches/include/linux" ]; then
    cp -a "$SUSFS_DIR/kernel_patches/include/linux/." "$COMMON_DIR/include/linux/"
  fi
  apply_patch_strict "$KSU_DIR" "$susfs_10" "SUSFS 10 号（KernelSU 侧）"
  apply_patch_strict "$COMMON_DIR" "$susfs_50" "SUSFS 50 号（内核侧）"
fi

# ---------- ZeroMount VFS 补丁 ----------
if [ "$ENABLE_ZEROMOUNT" = "1" ]; then
  # 优先使用包内 6.18 重写补丁（运行 #3 证实 6.12 原补丁无法干净应用）；
  # 仅当用户显式覆盖 ZEROMOUNT_COMMIT 时才走上游仓库路径。
  zm_patch=""
  if [ -z "$ZEROMOUNT_COMMIT" ] && [ -f "$SCRIPT_DIR/patches/60_zeromount-6.18.patch" ]; then
    zm_patch="$SCRIPT_DIR/patches/60_zeromount-6.18.patch"
    log "使用包内 ZeroMount 6.18 重写补丁：patches/60_zeromount-6.18.patch"
  fi
  if [ -z "$zm_patch" ]; then
  log "获取 ZeroMount 上游补丁仓库（Enginex0/Super-Builders）"
  if [ -d "$ZM_DIR/.git" ]; then
    clean_tree "$ZM_DIR"
    git -C "$ZM_DIR" fetch origin
    git -C "$ZM_DIR" checkout -f origin/HEAD >/dev/null 2>&1 || true
  else
    git clone --depth 1 "$ZEROMOUNT_REPO" "$ZM_DIR"
  fi
  if [ -n "$ZEROMOUNT_COMMIT" ]; then
    git -C "$ZM_DIR" fetch origin "$ZEROMOUNT_COMMIT" || die "按 SHA 拉取 ZeroMount 提交 $ZEROMOUNT_COMMIT 失败，中止"
    git -C "$ZM_DIR" checkout -f FETCH_HEAD
  fi
  clean_tree "$ZM_DIR"

  if [ -d "$ZM_DIR/android17-6.18" ]; then
    zm_patch="$(find "$ZM_DIR/android17-6.18" -name '60_zeromount*.patch' | sort | head -n 1)"
    [ -n "$zm_patch" ] && log "找到上游 android17-6.18 的 ZeroMount 60 号补丁"
  fi
  if [ -z "$zm_patch" ]; then
    log "上游无 android17-6.18 的 60 号补丁，尝试移植 $ZEROMOUNT_FALLBACK_DIR 的 60 号补丁（实验性）"
    zm_patch="$(find "$ZM_DIR/$ZEROMOUNT_FALLBACK_DIR" -name '60_zeromount*.patch' 2>/dev/null | sort | head -n 1 || true)"
    [ -n "$zm_patch" ] || die "ZeroMount 上游找不到可用的 60 号补丁，中止"
  fi
  fi
  # 必须干净应用：dry-run 失败直接中止并输出失败 hunk，绝不带半截补丁编译。
  apply_patch_strict "$COMMON_DIR" "$zm_patch" "ZeroMount 60 号 VFS（6.18 重写）"
fi

# ---------- 阶段 4：KernelSU 内置注入与配置逐项校验 ----------
stage 4 "注入 KernelSU 驱动并逐项校验 selected.config"
log "注入 KernelSU 驱动（内置模式）"
ln -sfn "$KSU_DIR/kernel" "$COMMON_DIR/drivers/kernelsu"
if ! grep -q 'kernelsu' "$COMMON_DIR/drivers/Makefile"; then
  printf 'obj-$(CONFIG_KSU) += kernelsu/\n' >> "$COMMON_DIR/drivers/Makefile"
fi
if ! grep -q 'drivers/kernelsu/Kconfig' "$COMMON_DIR/drivers/Kconfig"; then
  # 在 drivers/Kconfig 最后一个 endmenu 之前插入 source 行
  python3 - "$COMMON_DIR/drivers/Kconfig" <<'PYEOF'
import sys
path = sys.argv[1]
text = open(path).read()
line = 'source "drivers/kernelsu/Kconfig"\n'
idx = text.rfind("endmenu")
if idx == -1:
    text += line
else:
    text = text[:idx] + line + text[idx:]
open(path, "w").write(text)
PYEOF
fi

# kmi-trim：移除受保护导出清单，避免新增符号被 ABI 检查拦截（与 SUSFS 上游说明一致）
rm -f "$COMMON_DIR/android/abi_gki_protected_exports_aarch64" \
      "$COMMON_DIR/android/abi_gki_protected_exports_x86_64"

# ---------- 配置：gki_defconfig + selected.config 逐项校验 ----------
log "生成配置（gki_defconfig + selected.config）"
rm -rf "$OUT_DIR"
make -C "$COMMON_DIR" O="$OUT_DIR" ARCH="$ARCH" LLVM=1 gki_defconfig >/dev/null

# ZeroMount 配置名以补丁实际 Kconfig 为准
zm_symbol="CONFIG_ZEROMOUNT"
if [ "$ENABLE_ZEROMOUNT" = "1" ]; then
  if grep -rqs '^config ZEROMOUNT' "$COMMON_DIR/fs/Kconfig" "$COMMON_DIR/drivers/Kconfig" 2>/dev/null; then
    zm_symbol="CONFIG_ZEROMOUNT"
  elif grep -rqs '^config NOMOUNT' "$COMMON_DIR/fs/Kconfig" "$COMMON_DIR/drivers/Kconfig" 2>/dev/null; then
    zm_symbol="CONFIG_NOMOUNT"
    log "ZeroMount 补丁实际配置名为 CONFIG_NOMOUNT，改用该符号"
  else
    die "ZeroMount 补丁未引入 CONFIG_ZEROMOUNT/CONFIG_NOMOUNT 配置，中止"
  fi
fi

apply_config_line() {
  local line="$1"
  case "$line" in
    ''|'#'*)
      if printf '%s' "$line" | grep -Eq '^# CONFIG_[A-Z0-9_]+ is not set$'; then
        local sym
        sym="$(printf '%s' "$line" | sed -E 's/^# (CONFIG_[A-Z0-9_]+) is not set$/\1/')"
        "$COMMON_DIR/scripts/config" --file "$OUT_DIR/.config" --disable "${sym#CONFIG_}"
      fi
      ;;
    CONFIG_*=y) local s="${line%%=*}"; "$COMMON_DIR/scripts/config" --file "$OUT_DIR/.config" --enable "${s#CONFIG_}";;
    CONFIG_*=m) local s="${line%%=*}"; "$COMMON_DIR/scripts/config" --file "$OUT_DIR/.config" --module "${s#CONFIG_}";;
    CONFIG_*=*) local s="${line%%=*}"; "$COMMON_DIR/scripts/config" --file "$OUT_DIR/.config" --set-val "${s#CONFIG_}" "${line#*=}";;
    *) die "selected.config 存在无法识别的行：$line" ;;
  esac
}

while IFS= read -r line || [ -n "$line" ]; do
  # 功能开关关闭时跳过对应配置
  if [ "$ENABLE_SUSFS" != "1" ] && [ "$line" = "CONFIG_KSU_SUSFS=y" ]; then continue; fi
  if [ "$ENABLE_ZEROMOUNT" != "1" ] && [ "$line" = "CONFIG_ZEROMOUNT=y" ]; then continue; fi
  if [ "$line" = "CONFIG_ZEROMOUNT=y" ]; then line="${zm_symbol}=y"; fi
  apply_config_line "$line"
done < "$SCRIPT_DIR/selected.config"

"$COMMON_DIR/scripts/config" --file "$OUT_DIR/.config" \
  --set-str LOCALVERSION "$LOCALVERSION" --disable LOCALVERSION_AUTO
make -C "$COMMON_DIR" O="$OUT_DIR" ARCH="$ARCH" LLVM=1 olddefconfig >/dev/null

log "逐项校验 selected.config 是否生效"
verify_config_line() {
  local line="$1"
  case "$line" in
    ''|'#'*)
      if printf '%s' "$line" | grep -Eq '^# CONFIG_[A-Z0-9_]+ is not set$'; then
        grep -qxF "$line" "$OUT_DIR/.config" || die "配置未生效：$line（.config 中实际为 $(grep -E "^${line:2:40}" "$OUT_DIR/.config" || echo 缺失)）"
      fi
      ;;
    CONFIG_*=*)
      grep -qxF "$line" "$OUT_DIR/.config" || die "配置未生效：$line（olddefconfig 后被丢弃或改值，检查 Kconfig 名称与依赖）"
      ;;
  esac
}
while IFS= read -r line || [ -n "$line" ]; do
  if [ "$ENABLE_SUSFS" != "1" ] && [ "$line" = "CONFIG_KSU_SUSFS=y" ]; then continue; fi
  if [ "$ENABLE_ZEROMOUNT" != "1" ] && [ "$line" = "CONFIG_ZEROMOUNT=y" ]; then continue; fi
  if [ "$line" = "CONFIG_ZEROMOUNT=y" ]; then line="${zm_symbol}=y"; fi
  verify_config_line "$line"
done < "$SCRIPT_DIR/selected.config"
log "选中配置全部生效"

if [ "$PREFLIGHT_ONLY" = "1" ]; then
  # 编译探针：真编最小目标 + 补丁代码目标，证明当前 clang 能编 6.18 源码，
  # 且 SUSFS/ZeroMount 移植与 KernelSU 驱动代码本身能编过；
  # 探针失败在此定位，不等完整编译才暴露。
  probe_targets=("init/version.o")
  [ "$ENABLE_SUSFS" = "1" ] && probe_targets+=("fs/susfs.o")
  [ "$ENABLE_ZEROMOUNT" = "1" ] && probe_targets+=("fs/zeromount.o")
  probe_targets+=("drivers/kernelsu/built-in.a")
  probe_passed=""
  for probe_target in "${probe_targets[@]}"; do
    log "预检编译探针：编译 $probe_target（验证 clang $clang_major 能编 6.18 源码与补丁代码）"
    if ! make -C "$COMMON_DIR" O="$OUT_DIR" ARCH="$ARCH" LLVM=1 -j"$JOBS" "$probe_target"; then
      die "预检编译探针失败：目标 $probe_target 编译不过。先看上方第一个 error 定位（工具链版本/缺头文件/补丁移植语义错误/Kconfig 依赖），修复后再跑完整编译"
    fi
    [ -f "$OUT_DIR/$probe_target" ] || die "预检编译探针未产出 $probe_target，中止"
    log "预检编译探针通过：$probe_target 编译成功"
    probe_passed="${probe_passed:+$probe_passed,}$probe_target"
  done

  mkdir -p "$DIST_PREFLIGHT_DIR"
  {
    echo "pack_version=$PACK_VERSION_SELF"
    echo "device=$DEVICE_MODEL android=$ANDROID_VERSION arch=$ARCH page_size=$PAGE_SIZE"
    echo "target_uname=$TARGET_UNAME"
    echo "kernel_commit=$(git -C "$COMMON_DIR" rev-parse HEAD)"
    echo "kernel_tag=${KERNEL_TAG:-none} release_branch=${KERNEL_RELEASE_BRANCH:-none} source_method=$KERNEL_SOURCE_METHOD source_ref=$KERNEL_SOURCE_REF"
    echo "kernelsu=$KERNELSU_VERSION commit=$(git -C "$KSU_DIR" rev-parse HEAD)"
    echo "susfs=$SUSFS_VERSION branch=$SUSFS_BRANCH enable=$ENABLE_SUSFS"
    echo "zeromount_enable=$ENABLE_ZEROMOUNT symbol=$zm_symbol"
    echo "clang_major=$clang_major probe=$probe_passed result=pass"
    echo "preflight_time_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "project_fingerprint=$PROJECT_FINGERPRINT"
    echo "effective_fingerprint=$EFFECTIVE_FINGERPRINT"
    echo "fingerprint_overridden=$FINGERPRINT_OVERRIDDEN"
    echo "overrides=${BUILD_OVERRIDES:-none}"
    echo "result=preflight_pass"
  } > "$DIST_PREFLIGHT_DIR/preflight-report.txt"
  write_manifest "$DIST_PREFLIGHT_DIR/build-manifest.txt" "preflight_pass"
  cp -f "$SCRIPT_DIR/version.env" "$DIST_PREFLIGHT_DIR/version.env"
  (cd "$DIST_PREFLIGHT_DIR" && sha256sum preflight-report.txt build-manifest.txt version.env > SHA256SUMS)

  log "预检通过：源码锁定提交 $KERNEL_COMMIT（$KERNEL_VERSION）、SUSFS/ZeroMount 补丁应用、selected.config 逐项校验、编译探针均已通过。"
  log "预检报告在 $DIST_PREFLIGHT_DIR（未触碰 $DIST_DIR 旧产物）；预检模式不做完整编译，未产出 Image。确认无误后以 PREFLIGHT_ONLY=0 重新运行完整编译。"
  exit 0
fi

# ---------- 阶段 5：编译 ----------
stage 5 "编译 Image"
log "开始编译 Image（-j${JOBS}），这一步通常需要几十分钟"
make -C "$COMMON_DIR" O="$OUT_DIR" ARCH="$ARCH" LLVM=1 -j"$JOBS" Image

image_path="$OUT_DIR/arch/arm64/boot/Image"
[ -f "$image_path" ] || die "编译结束但未找到 Image：$image_path"

log "校验 Image 版本串"
if strings "$image_path" | grep -qF "$TARGET_UNAME"; then
  log "版本串匹配：$TARGET_UNAME"
elif strings "$image_path" | grep -qF "Linux version $KERNEL_VERSION"; then
  die "Image 版本为 $KERNEL_VERSION 但版本串与目标 $TARGET_UNAME 不完全一致，中止产出"
else
  die "Image 中找不到目标版本串 $TARGET_UNAME，中止产出"
fi

# ---------- 阶段 6：产出与校验清单 ----------
stage 6 "产出 dist 产物与 SHA256SUMS"
# 旧 dist 产物整体移走，避免残留文件混入本次 SHA256SUMS。
if [ -d "$DIST_DIR" ] && [ -n "$(ls -A "$DIST_DIR" 2>/dev/null)" ]; then
  rm -rf "$DIST_PREV_DIR"
  mv "$DIST_DIR" "$DIST_PREV_DIR"
  log "旧 dist 产物已移至 $DIST_PREV_DIR，本次 SHA256SUMS 只列本次产物"
fi
mkdir -p "$DIST_DIR"
cp -f "$image_path" "$DIST_DIR/Image"
cp -f "$OUT_DIR/.config" "$DIST_DIR/.config"
cp -f "$SCRIPT_DIR/version.env" "$DIST_DIR/version.env"
{
  echo "pack_version=$PACK_VERSION_SELF"
  echo "device=$DEVICE_MODEL android=$ANDROID_VERSION arch=$ARCH page_size=$PAGE_SIZE"
  echo "target_uname=$TARGET_UNAME"
  echo "kernel_commit=$(git -C "$COMMON_DIR" rev-parse HEAD)"
  echo "kernel_tag=${KERNEL_TAG:-none} release_branch=${KERNEL_RELEASE_BRANCH:-none} source_method=$KERNEL_SOURCE_METHOD source_ref=$KERNEL_SOURCE_REF"
  echo "kernelsu=$KERNELSU_VERSION commit=$(git -C "$KSU_DIR" rev-parse HEAD)"
  echo "susfs=$SUSFS_VERSION branch=$SUSFS_BRANCH enable=$ENABLE_SUSFS"
  echo "zeromount_enable=$ENABLE_ZEROMOUNT symbol=$zm_symbol"
  echo "project_fingerprint=$PROJECT_FINGERPRINT"
  echo "effective_fingerprint=$EFFECTIVE_FINGERPRINT"
  echo "fingerprint_overridden=$FINGERPRINT_OVERRIDDEN"
  echo "overrides=${BUILD_OVERRIDES:-none}"
  echo "build_time_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$DIST_DIR/build-info.txt"
write_manifest "$DIST_DIR/build-manifest.txt" "build_complete"
(cd "$DIST_DIR" && sha256sum Image .config version.env build-info.txt build-manifest.txt > SHA256SUMS)

log "编译完成，产物在 $DIST_DIR："
ls -lh "$DIST_DIR"
log "注意：dist/Image 是裸内核镜像，不能直接 fastboot 刷入；需用原厂 boot 模板重打包为 boot.img 后再刷。"

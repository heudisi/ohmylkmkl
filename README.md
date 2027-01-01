# 一加 16 KernelSU GKI 内核编译包

为一加 16（型号 **PYB110**，Android 17，aarch64，4K 页）编译与原厂版本串
`6.18.21-android17-5-g5489049a8442-ab16881216-4k` 对齐的 GKI 内核，
内置 KernelSU，并尝试加入 SUSFS 与 ZeroMount VFS 补丁。

> 本包只支持一加 16 / PYB110。其他机型不要使用。
>
> 编译包版本 `pack_version=2027.01.02-7`。更新时必须**整包覆盖上传**
> （`version.env`、`build-match.sh`、`.github/workflows/build-match.yml`
> 同一批），不要分批只传单个文件：三处版本握手不一致时工作流和脚本都会
> 直接中止，并提示整包覆盖。`flash.sh` / `verify.sh` 同样带版本握手，
> 并核对 `dist/build-manifest.txt` 的包版本、目标版本串与项目指纹，
> 旧产物或不匹配产物直接拒绝。
>
> ℹ️ pack `2027.01.02-5` 修复真实预检运行 #1 的失败：锁定提交
> `5489049a8442` 不在 `android17-6.18` 主分支历史中，按主分支/SHA
> 拉取必然找不到。经查 AOSP GKI 发布页，该提交是 6.18.21 June 2026
> 发布分支 `android17-6.18-2026-06` 的 r73 标签
> `android17-6.18-2026-06_r73`（SHA 前缀 `5489049a844229f181e7`，
> 2026-11-10）。脚本现优先按标签 depth=1 拉取并校验 HEAD 前缀与
> Makefile 版本 6.18.21，标签失败才回退主分支 + SHA 路径；
> manifest 记录标签、发布分支、获取方式与实际 HEAD。更新仍须
> **整包覆盖上传**（含工作流），不要只传单个文件。
>
> ℹ️ pack `2027.01.02-6` 另修复真实预检运行 #2 的失败：源码标签拉取
> 与 KernelSU v3.3.2 校验均通过，但 SUSFS 10 号补丁 dry-run 失败。
> 根因是 SUSFS 社区移植分支已同步到 KernelSU main 提交 `3881342`
> （2026-12-31），10 号补丁针对该提交生成，与 v3.3.2 标签
> （`fdd2012b`，2026-12-12）错位。现 SUSFS 开启时 KernelSU 锁定
> `388134249f2d48c55478b9531755d6c87ce60047`、SUSFS 钉死
> `4018fb4a9c9698b5ae616d638a817799fec70f7d`；SUSFS 关闭时仍用
> v3.3.2。补丁 dry-run 失败时日志会列出失败文件与 hunk。
>
> ℹ️ pack `2027.01.02-7` 修复真实预检运行 #3 的失败：源码标签、
> KernelSU、SUSFS 10 号与 50 号补丁均已通过，失败在 ZeroMount
> 60 号补丁——上游最高只到 android16-6.12，6.12 原补丁无法在
> 6.18.21（已应用 SUSFS 50）上干净应用。本包新增自带重写补丁
> `patches/60_zeromount-6.18.patch`：按 6.18 实际上下文重写
> （readdir 改用 CLASS(fd_pos) 结构、task_mmu/stat 钩子移到
> 6.18 对应位置），功能语义与上游一致，脚本优先使用包内补丁，
> 不再直接套 6.12 原补丁；应用不干净仍立即中止并输出失败 hunk。
> 本地已验证该补丁对 r73 + SUSFS 50 源码树 fuzz=0 干净应用；
> 编译探针（fs/zeromount.o 等）与真机可用性仍待 Actions 预检
> 与刷入验证。更新须整包覆盖上传（含 `patches/` 目录与工作流）。
>
> ⚠️ 仓库是**公开**的：不要把原厂 `boot.img` / `init_boot.img` 模板
> （如 `boot-template.img`）提交到仓库，`.gitignore` 已忽略 `*.img`，
> 但手动强制添加仍会泄露原厂镜像。重打包请在本地或一加 16 空间里做。

## 锁定版本与来源

| 组件 | 锁定值 | 来源 |
|---|---|---|
| 内核 | 6.18.21，发布分支 `android17-6.18-2026-06` 的 r73 标签 `android17-6.18-2026-06_r73`，提交短哈希 `5489049a8442` | 原厂版本串中的 `g5489049a8442`；源码 `android.googlesource.com/kernel/common`，优先按标签 depth=1 拉取 |
| KernelSU | `v3.3.2` 内置（非 LKM），提交钉死前缀 `fdd2012b` | 官方仓库 `tiann/KernelSU`；checkout 标签后校验 HEAD 前缀，不一致中止 |
| SUSFS | `v2.4.0` 社区移植，分支 `gki-android17-6.18` | `LingLuo17/susfs4ksu`（官方 SUSFS 尚无 6.18 分支） |
| ZeroMount VFS | 60 号补丁 | `Enginex0/Super-Builders`；上游最高到 `android16-6.12`，6.18 为移植尝试 |

选中功能（`selected.config`）：`ksu-setup / kprobes / overlayfs / tmpfs-xattr /
kmi-trim / susfs / zeromount-vfs`，手动钩子不使用（官方不支持，只用 Kprobes）。

## 用 GitHub Actions 编译（推荐）

本包所在仓库：`heudisi/ohmylkmkl`（「主要」分支）。

先预检、后完整编译，不要一上来就跑完整编译：

1. 打开仓库的 **Actions** 页，选择 **Build OnePlus 16 GKI Kernel (6.18.21)**。
2. 点 **Run workflow**，参数保持默认：`preflight_only=1`（快速预检）、
   SUSFS、ZeroMount 都启用，再点绿色按钮。
3. 预检只需几分钟：验证源码锁定提交、SUSFS/ZeroMount 补丁能否干净应用、
   `selected.config` 是否逐项生效，并真编编译探针（`init/version.o`，
   按开关加编 `fs/susfs.o`、`fs/zeromount.o`，并编
   `drivers/kernelsu/built-in.a`），证明 clang 能编 6.18 源码且
   SUSFS/ZeroMount 移植与 KernelSU 驱动代码能编过；不做完整编译，报告写到
   `dist-preflight/`（不触碰 `dist/` 旧产物）。成功后在 **Artifacts**
   可下载预检产物（名字带运行号与包版本，如
   `oneplus16-gki-6.18.21-preflight-r12-pack2027.01.02-7`，保留 14 天）。
4. 预检通过后，再次 **Run workflow**，把 `preflight_only` 改为 `0`
   做完整编译（通常几十分钟，工作流超时上限 355 分钟）。
   成功后在运行页面下方 **Artifacts** 下载 dist 产物（名字带运行号与
   包版本，如 `oneplus16-gki-6.18.21-dist-r13-pack2027.01.02-7`），
   内含 `Image`、`.config`、`build-info.txt`、`build-manifest.txt`、`SHA256SUMS`
   （只列本次产物，旧产物在本地会被移走为 `dist-prev/`）。
5. 失败时点开红色步骤看日志，日志里有 `[阶段 x/6]` 标记定位失败环节；
   无论成功、失败、取消还是超时，Actions 都会上传 `build.log` 产物
   （名字带运行号与包版本）。补丁应用不干净、配置未生效、版本串不一致
   都会让脚本以非零状态中止，日志会写明是哪一项。
   若第一步「Validate pack version handshake」就失败，说明仓库文件是
   分批上传的混版，按提示整包覆盖上传后重试。

工作流说明：Ubuntu 24.04 默认 clang 18 低于脚本要求的 19+，工作流会自动
安装 clang-20 全套（clang/lld/llvm 同主版本，脚本对混版本硬中止）并设为
默认，同时释放 runner 磁盘空间；同分支重复触发时排队等待，不自动取消
正在跑的长编译（concurrency `cancel-in-progress: false`）；
工作流权限为最小只读（`permissions: contents: read`）；
源码缓存用精确 key（含锁定提交 `5489049a8442` 与 pack 版本），
不设 `restore-keys`，不跨目标恢复旧脏源码树。

## 本地编译

需要 Linux（Ubuntu 24.04 左右）、约 60 GB 磁盘、8 GB 以上内存。
注意 Ubuntu 24.04 默认 clang 18 低于脚本要求的 19+，需装 clang-20 并设为默认：

```bash
sudo apt-get install -y clang-20 lld-20 llvm-20 flex bison bc libssl-dev libelf-dev dwarves python3 patch git make
PREFLIGHT_ONLY=1 bash build-match.sh
bash build-match.sh
bash verify.sh
```

先用 `PREFLIGHT_ONLY=1` 跑快速预检（源码锁定、补丁应用、配置生效、
编译探针含 SUSFS/ZeroMount/KernelSU 目标，几分钟；报告写
`dist-preflight/`，不删 `dist/` 旧产物），
通过后再去掉该变量做完整编译（旧 `dist/` 产物移走为 `dist-prev/`，
`SHA256SUMS` 只列本次产物）。全程日志 tee 到 `build.log`，
并输出 `[阶段 x/6]` 标记。脚本启动时会校验版本握手：
`version.env` 的 `PACK_VERSION` 与脚本 `pack_version` 不一致直接中止，
提示整包覆盖。clang/ld.lld/llvm-ar/llvm-objcopy 主版本不一致也会
直接中止，不再只警告。

可选环境变量：`PREFLIGHT_ONLY=1`、`ENABLE_SUSFS=0`、`ENABLE_ZEROMOUNT=0`
（ZeroMount 依赖 SUSFS，不能单独开）、`JOBS=<并行数>`（仍受内存封顶）、
`WORK_DIR`、`DIST_DIR`。也支持覆盖 `TARGET_UNAME`、`KERNEL_COMMIT`、
`KSU_VERSION`、`SUSFS_VERSION`/`SUSFS_BRANCH`/`SUSFS_COMMIT`、
`ZEROMOUNT_COMMIT` 等实际输入：覆盖构建会重算**有效构建指纹**并把全部
实际输入写入 `build-manifest.txt`，有效指纹与项目指纹不一致时明确标注
覆盖项，不冒充项目默认配置。指纹已规范化：`kernel_commit` 统一截前
12 位（短/全哈希等价），`selected.config` 身份哈希只按有效配置行计算
（去注释/空行、按开关过滤/补齐），补丁清单按有效开关生成；覆盖构建
（如关 ZeroMount 只编 SUSFS）的产物在空间对齐开关后指纹相等，可正常
导入核对。`flash.sh` / `verify.sh` 的 manifest 与 SHA256SUMS 绑定所选
镜像（`BOOT_IMG` / `IMAGE_FILE`）同目录，不再按固定路径找第一个，
请把 `build-manifest.txt`、`SHA256SUMS` 与镜像放在同一目录。手改补丁清单 `selected.config` 或缺失身份
文件（`version.env`/`selected.config`）会直接中止，改清单请在空间重新
生成整包。

脚本行为要点：

- 先清理已有源码树的脏改动，再切换到锁定提交，避免旧补丁残留串版。
- SUSFS 按上游顺序应用 10 号（KernelSU 侧）与 50 号（内核侧）补丁。
- ZeroMount 先找上游 `android17-6.18` 的 60 号补丁；没有则尝试移植
  `android16-6.12` 的 60 号补丁，**应用不干净立即中止**，不产出半成品。
- `selected.config` 每一项应用后逐项校验生效，任一未生效中止。
- 编译后校验 Image 版本串与目标完全一致才产出 `dist/`，
  并写入 `build-manifest.txt`（项目/有效指纹、覆盖项、全部实际输入、
  解析后的各仓库提交）；预检同样在 `dist-preflight/` 写 manifest。
- 锁定提交不在主分支历史中：脚本优先按发布标签 `android17-6.18-2026-06_r73` depth=1 拉取并校验 HEAD 前缀 `5489049a8442` 与 Makefile 版本 6.18.21；标签拉取失败才回退主分支 + SHA 路径，都失败才中止。

## 刷机前必须知道

- `dist/Image` 是**裸内核镜像，不能直接 fastboot 刷入**。需要用原厂
  `boot.img` 作模板重打包（保留原厂 boot 头与 AVB 结构）得到 `boot.img`，
  并把它的 SHA256 写入 `dist/SHA256SUMS`，`flash.sh` 才会接受。
- 刷之前把原厂 `boot`、`init_boot` 备份到电脑上（不要只存在手机里），
  确认 bootloader 已解锁，并知道如何用 fastboot 刷回原厂镜像救砖。
- `flash.sh` 默认只预演：`bash flash.sh` 只做机型校验并打印将要执行的步骤。
  真刷需要显式确认：

  ```bash
  FLASH_DRY_RUN=0 FLASH_CONFIRM=YES_I_UNDERSTAND bash flash.sh
  ```

  脚本会校验 PYB110 + oplus + Android 17 + 6.18 内核四项全部匹配、
  镜像 SHA256 一致、多设备时锁定序列号、bootloader 已解锁、
  当前槽位与分区大小，任一不满足都会中止。

## 未验证边界（如实说明）

- 本包**尚未实际编译验证**：ZeroMount 6.12 → 6.18 补丁移植是否能干净应用、
  SUSFS 社区移植与 KernelSU v3.3.2 组合是否能编译通过，都要以第一次
  Actions 运行结果为准。脚本的中止逻辑只能防止半成品，不能保证一定能编过。
- 编译通过也不等于能开机：未做真机刷入验证，厂商模块（Wi-Fi、相机等）
  与新内核的 ABI 兼容、ZeroMount 应用里 SUSFS/VFS 是否变为可用，
  都需要真机确认。
- 刷入自定义内核有不开机、数据丢失甚至变砖风险，责任自负；
  没有原厂备份和救砖经验不要刷。

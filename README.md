# 一加 16 KernelSU GKI 内核编译包

为一加 16（型号 **PYB110**，Android 17，aarch64，4K 页）编译与原厂版本串
`6.18.21-android17-5-g5489049a8442-ab16881216-4k` 对齐的 GKI 内核，
内置 KernelSU，并尝试加入 SUSFS 与 ZeroMount VFS 补丁。

> 本包只支持一加 16 / PYB110。其他机型不要使用。

## 锁定版本与来源

| 组件 | 锁定值 | 来源 |
|---|---|---|
| 内核 | ACK `android17-6.18` 分支，6.18.21，提交短哈希 `5489049a8442` | 原厂版本串中的 `g5489049a8442`；源码 `android.googlesource.com/kernel/common` |
| KernelSU | `v3.3.2` 内置（非 LKM） | 官方仓库 `tiann/KernelSU` 发布标签 |
| SUSFS | `v2.4.0` 社区移植，分支 `gki-android17-6.18` | `LingLuo17/susfs4ksu`（官方 SUSFS 尚无 6.18 分支） |
| ZeroMount VFS | 60 号补丁 | `Enginex0/Super-Builders`；上游最高到 `android16-6.12`，6.18 为移植尝试 |

选中功能（`selected.config`）：`ksu-setup / kprobes / overlayfs / tmpfs-xattr /
kmi-trim / susfs / zeromount-vfs`，手动钩子不使用（官方不支持，只用 Kprobes）。

## 用 GitHub Actions 编译（推荐）

1. 把本目录全部文件上传到 GitHub 仓库（包括 `.github/workflows/build-match.yml`）。
2. 打开仓库的 **Actions** 页，选择 **Build OnePlus 16 GKI Kernel (6.18.21)**。
3. 点 **Run workflow**，参数保持默认（SUSFS、ZeroMount 都启用），再点绿色按钮。
4. 等待编译完成（通常几十分钟）。成功后在运行页面下方 **Artifacts**
   下载 `oneplus16-gki-6.18.21-dist`，内含 `Image`、`.config`、
   `build-info.txt`、`SHA256SUMS`。
5. 失败时点开红色步骤看日志：补丁应用不干净、配置未生效、版本串不一致
   都会让脚本以非零状态中止，日志会写明是哪一项。

## 本地编译

需要 Linux（Ubuntu 24.04 左右）、约 60 GB 磁盘、8 GB 以上内存：

```bash
sudo apt-get install -y clang lld llvm flex bison bc libssl-dev libelf-dev dwarves python3 patch git make
bash build-match.sh
bash verify.sh
```

可选环境变量：`ENABLE_SUSFS=0`、`ENABLE_ZEROMOUNT=0`（ZeroMount 依赖 SUSFS，
不能单独开）、`JOBS=<并行数>`（仍受内存封顶）、`WORK_DIR`、`DIST_DIR`。

脚本行为要点：

- 先清理已有源码树的脏改动，再切换到锁定提交，避免旧补丁残留串版。
- SUSFS 按上游顺序应用 10 号（KernelSU 侧）与 50 号（内核侧）补丁。
- ZeroMount 先找上游 `android17-6.18` 的 60 号补丁；没有则尝试移植
  `android16-6.12` 的 60 号补丁，**应用不干净立即中止**，不产出半成品。
- `selected.config` 每一项应用后逐项校验生效，任一未生效中止。
- 编译后校验 Image 版本串与目标完全一致才产出 `dist/`。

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

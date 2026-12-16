# 安装 Intel PTL 相机驱动

[English](README.md) · [硬件说明](../../README_CN.md) · [从源码编译](../../src/patch/6.17/README_CN.md)

## 1. 检查目标机

- 使用 Intel PTL / IPU7 平台和 Ubuntu 24.04 x86-64，系统需使用 GRUB 和 initramfs。`uname -r` 显示的完整内核版本必须与运行包匹配，内核需启用 `CONFIG_I2C_ATR=m` 或 `y`。
- 关闭 Secure Boot，在 BIOS 中启用 IPU 和相机 I²C 控制器。
- 如系统缺少匹配的 IPU7 固件，请从 Intel 官方仓库下载 [`ipu7ptl_fw.bin`](https://raw.githubusercontent.com/intel/ipu7-camera-bins/364b1d180dbe5f47545649ca7782d0e91e38eedf/lib/firmware/intel/ipu/ipu7ptl_fw.bin)，放到 `/lib/firmware/intel/ipu/ipu7ptl_fw.bin`。原始文件、`.xz` 和 `.zst` 三种形式只保留一份。安装器会按 [PTL 配置](../../src/patch/6.17/lib/platforms/ptl.conf) 校验解压后的 SHA-256。

## 2. 校验并解压

从[当前目录](./)下载一个运行包 `.tar.gz` 和配套的 `.tar.gz.sha256` 文件。同名运行包可能来自不同次构建。请将同一次下载的运行包和校验文件放入空目录，以 SHA-256 校验结果为准。以有 sudo 权限的用户在该目录打开 Bash。任一命令失败时先停止操作。

```bash
sudo apt-get update
sudo apt-get install -y tar gzip kmod zstd xz-utils cpio pciutils mokutil psmisc v4l-utils
```

```bash
archives=(g300-driver-intel-ptl-v*-k"$(uname -r)".tar.gz)
if [[ ${#archives[@]} == 1 && -f ${archives[0]} ]]; then
  pkg=${archives[0]%.tar.gz}
  sha256sum -c "$pkg.tar.gz.sha256" &&
    tar -xzf "$pkg.tar.gz" &&
    cd "$pkg"
else
  echo "Expected one PTL runtime archive for $(uname -r)" >&2
  false
fi
```

后续命令在解压目录执行。预检和安装都会自动校验文件、模块、源码记录及 SSDT。

## 3. 选择元数据模式并安装

关闭 OrbbecViewer 和其他采集程序。以下两种方式只执行一种。先运行预检命令，核对所选 SSDT，看到 `Preflight passed` 后再运行安装命令。

### 独立 EMB8 节点

预检

```bash
sudo bash copy_to_target_intel.sh --check
```

安装

```bash
sudo bash copy_to_target_intel.sh
```

### 图像首行元数据

预检

```bash
sudo bash copy_to_target_intel_nomtd.sh --check
```

安装

```bash
sudo bash copy_to_target_intel_nomtd.sh
```

### 预检未通过时

- 若提示 `Missing kernel dependencies`，在 Ubuntu 通用内核上可执行 `sudo apt-get install "linux-modules-extra-$(uname -r)"`，然后重新运行对应的预检命令。
- 若检测到已有 G300 DKMS 注册，先核对驱动版本和内核。确认迁移时，在预检和安装命令末尾都加上 `--replace-dkms`。若旧注册还用于其他内核，安装器会停止迁移。

### 安装完成后

保存安装器输出的备份路径，安装成功后重启。

## 4. 重启后验证画面

接好相机。请另行准备支持 PTL 的 OrbbecViewer 或 Orbbec SDK。按序列号选择相机，开启所需的图像流，确认画面持续更新。使用 EMB8 时，每路图像流需同时开启对应的元数据流。

## 5. 更换相机后重连

重连使用 Ubuntu 24.04 官方源的 `v4l-utils` 提供的 `media-ctl`，第 2 步已安装。先关闭所有采集程序并停止触发源。换线后，在运行包解压目录执行以下命令。

```bash
sudo bash reconnect.sh
```

脚本会重新枚举相关控制器上的所有相机，设备节点编号可能变化。核对检测到的相机数量，再打开 Viewer 或 SDK，重新选择相机并检查画面。

## 回退

关闭采集程序，按安装器输出的备份目录中的 `ROLLBACK.txt` 操作。备份位于 `/var/lib/g300-driver-intel/backup/<内核版本>/` 下。重启后核对恢复的驱动。

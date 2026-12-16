# Intel @PLATFORM@ 相机驱动运行包

驱动版本为 `@VERSION@`，目标内核为 `@KERNEL@`。请使用 Ubuntu 24.04 x86-64、GRUB 和 initramfs。先运行 `uname -r`，完整内核版本必须与目标内核一致。

## 1. 准备目标机

接好相机并供电。在 BIOS 中启用 IPU 和相机 I²C 控制器，确认 Secure Boot 已关闭。内核需启用 `CONFIG_I2C_ATR=m` 或 `y`。

**仅 PTL**　如系统缺少匹配的 IPU7 固件，请从 Intel 官方仓库下载 [`ipu7ptl_fw.bin`](https://raw.githubusercontent.com/intel/ipu7-camera-bins/364b1d180dbe5f47545649ca7782d0e91e38eedf/lib/firmware/intel/ipu/ipu7ptl_fw.bin)，放到 `/lib/firmware/intel/ipu/ipu7ptl_fw.bin`。原始文件、`.xz` 和 `.zst` 三种形式只保留一份。安装器会按包内 `lib/platforms/ptl.conf` 中的 `FIRMWARE_SHA256` 校验解压后的内容。

将运行包和配套的 `.sha256` 放在同一目录。在该目录打开 Bash，依次执行以下命令。任一步失败时请停止。

```bash
sudo apt-get update
sudo apt-get install -y tar gzip kmod zstd xz-utils cpio pciutils mokutil psmisc v4l-utils
sha256sum -c '@PACKAGE@.tar.gz.sha256' && tar -xzf '@PACKAGE@.tar.gz'
cd '@PACKAGE@'
```

预检和安装都会自动校验文件、模块、源码记录及 SSDT。请保留完整解压目录，包括 `lib/`。

## 2. 选择安装方式

关闭 OrbbecViewer 和其他采集程序。以下两种方式只执行一种。先运行预检命令。PTL 用户请核对所选 SSDT。看到 `Preflight passed` 后再运行安装命令。

### 默认安装（PTL 使用独立 EMB8 节点）

预检

```bash
sudo bash copy_to_target_intel.sh --check
```

安装

```bash
sudo bash copy_to_target_intel.sh
```

### 图像首行元数据（仅 PTL）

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

保存安装器输出的备份路径，安装成功后重启。若板卡要求首次部署后断电上电，请按板卡说明操作。

## 3. 验证画面

重启后接好相机。请用支持该平台的 OrbbecViewer 或 Orbbec SDK 选择相机并开启所需的流，确认画面持续更新。PTL 使用 EMB8 时，每路图像流需同时开启对应的元数据流。

## 4. PTL 重连与故障处理

Ubuntu 24.04 官方源的 `v4l-utils` 提供重连所需的 `media-ctl`。更换 PTL 相机连接后，关闭采集程序并停止触发源。在解压目录执行 `sudo bash reconnect.sh`。这会重新枚举所有相关相机，设备节点可能变化。重新打开 Viewer 或 SDK 并选择相机。

如需回退，关闭采集程序，按备份目录内的 `ROLLBACK.txt` 操作，重启后核对驱动。反馈问题时请提供 `BUILD_INFO`、实际接线和出错命令的输出。

# Intel G3xx 1.0.09 开源安装

[English](README.md) | 简体中文

## 支持平台

| Intel 平台 | IPU | Git 分支 |
|---|---|---|
| Arrow Lake（ARL） | IPU6 | [master](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/tree/master)（默认） |
| Panther Lake（PTL） | IPU7 | [PTL](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/tree/PTL) |

本文档适用于 Intel ARL 平台，系统为 Ubuntu 24.04 x86_64，目标内核为 `6.17.0-14-generic`，解串器为 MAX9296A。PTL 用户请参阅 [PTL 分支安装指南](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/blob/PTL/README_CN.md)。

## 获取仓库

```bash
cd ~
git clone -b master https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver.git Orbbec_G3xx_Intel_GMSL_ARL
cd Orbbec_G3xx_Intel_GMSL_ARL
```

## 安装 MAX9296A 预编译包

Ubuntu 24.04 x86_64，目标内核 `6.17.0-14-generic`。在仓库根目录执行以下命令，随后按下文重启并验证。

```bash
bash 01-tools.sh &&
bash 04-install.sh --archive bin/MAX9296A/6.17.0-14-generic/v1.0.09/g300-driver-intel-v1.0.09-k6.17.0-14-generic.tar.gz
```

## 从源码补丁编译

```bash
bash 01-tools.sh &&
bash 02-patch.sh &&
bash 03-build.sh &&
bash 04-install.sh
```

01 安装目标内核、头文件和所需工具。
仓库的 `downloads/` 随附 ACPICA 20260408 和 v4l-utils 1.30.1 源码包。01 需要编译工具时直接校验并使用本地包，文件缺失或损坏才联网补取。01 还会通过 apt 更新索引并安装所需的系统依赖和内核。03 首次编译时会下载 Linux 6.17.9 源码；若已放入校验通过的 `downloads/linux-6.17.9.tar.xz`，则直接复用。

02 从 Intel 官方 GitHub 浅拉取主仓库、IPU6 和 IPU7 的固定基线，再应用两份 1.0.09 累计补丁。首次操作需要访问 GitHub，失败可重跑。完整包内附三个 Git pack，可用 `bash 02-patch.sh --offline` 从本地还原驱动源码。
03 调用源码中的原项目入口编译 14 个模块，核对模块标识，再从源码编译 SSDT 并打包。编译会保留隔离 DKMS 记录。
04 检查包和板级 AML，并校验仓库自带的 IPU6 20250213 固件 `lib/firmware/ipu6epmtl_fw.bin`。目标文件有差异时先备份已有固件，再安装到 `/lib/firmware/intel/ipu/ipu6epmtl_fw.bin`。随后安装模块、SSDT 及 TGPIO 配套工具，更新启动配置。

## 重启与验证

安装完成后运行 sudo reboot，启动 6.17.0-14-generic。
```bash
uname -r
cd ~/Orbbec_G3xx_Intel_GMSL_ARL/package
bash verify.sh
v4l2-ctl --list-devices
```
随后使用匹配 SDK/Viewer 验证相机识别及开流。仅编译或安装检查通过不能替代实机出流验证。

## 安装包内的维护脚本

进入 `package/` 可找到重连脚本 `reconnect.sh`、元数据模式切换脚本 `switch_metadata.sh` 和验证脚本 `verify.sh`。设备发现辅助脚本为隐藏文件 `.g300_media_discovery.sh`，触发工具、服务和 udev 规则在 `tgpio/`。源码流程在 02 生成这些文件的源码，03 将它们装入驱动包。

## 原项目入口
执行 01 和 02 后，从仓库根目录进入源码目录。
```bash
cd source
bash build_all.sh --kernel 6.17.0-14-generic
bash make_package_g300_driver.sh --kernel 6.17.0-14-generic
```

默认模块在 out/1.0.09/6.17.0-14-generic/，包在 dist/v1.0.9/。已有构建输出时，编译与打包使用相同的新 G300_BUILD_DIR。外层 03 每次使用独立构建目录。

## 文件与故障
补丁在 src/patch/ARL/v1.0.09/，下载文件在 downloads/，源码在 source/，编译工作目录在 work/，安装包链接为 package/，日志在 logs/。失败时看日志最后的错误，仅重跑失败步骤。
手动打包前确认 iasl -v 显示 20260408。03、04 会按包内 G300_DES 核对对应板级 AML。修改板级源码后应重新确认接线与参考 AML。
TGPIO 运行依赖 BIOS 和物理同步接线。Secure Boot 需信任本机 DKMS 签名后加载模块。

## 源码

| Intel 上游仓库 | 基线提交 |
|---|---|
| [Intel-MIPI-CSI-Camera-Reference-Driver](https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver) | `8c83b94a7649f45cfe976c6d42d89662a060019a` |
| [ipu6-drivers](https://github.com/intel/ipu6-drivers) | `504893c3bd71240742be6430a6a46e1f5176a01f` |
| [ipu7-drivers](https://github.com/intel/ipu7-drivers) | `44bbc2de71fe5e7a5a7124d4c5e5900e70e13736` |

## 历史驱动包

v1.0.01 至 v1.0.08 的预编译驱动包按版本存放。请选择与目标内核匹配的文件，在仓库的 `bin/` 目录运行 `sha256sum -c SHA256SUMS` 可校验全部压缩包。 [历史驱动包](bin/MAX9296A/)

[验证记录](doc/validation/v1.0.09/RESULTS_CN.md)

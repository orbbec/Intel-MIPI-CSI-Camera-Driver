# Intel PTL 平台 Orbbec GMSL 相机驱动

[English](README.md)

本分支适用于 Intel Panther Lake（PTL）IPU7 平台上的 Orbbec 系列相机。

当前支持的相机型号包括 Gemini 335Lg 和 Gemini 305G。

| Linux 内核系列 | 直接安装 | 从源码编译 |
| --- | --- | --- |
| 6.17 | [下载运行包](bin/6.17/) · [安装与验证](bin/6.17/README_CN.md) | [集成 Patch 和工具](src/patch/6.17/) · [编译与打包](src/patch/6.17/README_CN.md) |

运行包命名为 `g300-driver-intel-ptl-v<版本>-k<完整内核版本>.tar.gz`。直接安装只需下载运行包 `.tar.gz` 和配套的 `.tar.gz.sha256` 文件。运行 `uname -r`，确认完整内核版本一致。

预检和安装会自动校验运行包。重启后使用支持 PTL 的 OrbbecViewer 或 Orbbec SDK 验证出图。

## 目录说明

以下目录均按内核系列划分。

- [`bin/`](bin/) 提供预编译驱动包、SHA-256 校验文件和安装说明。
- [`src/patch/`](src/patch/) 提供集成 Patch、配套脚本和编译说明。

## 平台要求

- **系统**　Ubuntu 24.04 x86-64，使用 GRUB 和 initramfs。IPU7 固件下载链接见[安装说明](bin/6.17/README_CN.md)。
- **接线**　PTL-UH 参考板使用 MAX96724 解串器，支持 LinkA/B/C/D。
- **元数据**　安装时可选择独立 EMB8 节点或图像首行元数据。

每个版本提供一个基于[指定 Intel 提交](src/patch/6.17/lib/ptl-base)的集成 Patch。[VERSION](src/patch/6.17/VERSION) 记录驱动版本。

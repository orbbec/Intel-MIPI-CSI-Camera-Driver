# 编译 Intel PTL 相机驱动

[English](README.md) · [安装预编译驱动](../../../bin/6.17/README_CN.md)

使用 Ubuntu 24.04 x86-64、Bash 和有 sudo 权限的普通账户，首次准备源码和依赖时需联网。编译机可运行其他内核。目标内核由 [PTL 配置](lib/platforms/ptl.conf)指定，需要对应的内核头文件，且 `CONFIG_I2C_ATR=m` 或 `y`。

## 脚本用途

| 在哪里执行 | 脚本 | 用途 |
| --- | --- | --- |
| Intel 源码目录 | `setup_build_env.sh` | 准备编译环境，使用 `--check` 检查依赖 |
| Intel 源码目录 | `build_all.sh` | 编译驱动模块 |
| Intel 源码目录 | `make_package_g300_driver.sh` | 生成运行包、开发源码包及校验文件 |
| 运行包解压目录 | `copy_to_target_intel.sh` | 安装独立 EMB8 节点模式 |
| 运行包解压目录 | `copy_to_target_intel_nomtd.sh` | 安装图像首行元数据模式 |
| 运行包解压目录 | `reconnect.sh` | 换线后重新枚举相机 |

请保留完整的构建目录和 `lib/`。请使用解压后的运行包内的脚本安装驱动和重连相机。

## 1. 准备 Intel 源码

从 Orbbec 仓库 `PTL` 分支根目录开始，在同一个 Bash 终端中执行。任一命令失败时先停止。首次执行时会在上一级目录克隆 Intel 官方源码，后续复用同一份 `intel-ptl` 和下载缓存。请使用专用目录。在同一终端重复编译已应用的补丁时，可直接从第 2 节开始。更换版本前，先按第 3 节撤销旧补丁，再更新公版仓库。以下 APT 命令只需首次执行。

```bash
sudo apt-get update
sudo apt-get install -y git ca-certificates
```

```bash
PTL_DIR="$PWD/src/patch/6.17"
(cd "$PTL_DIR" && sha256sum -c SHA256SUMS)
PATCH_FILE="$PTL_DIR/$(cat "$PTL_DIR/PTL_PATCH")"
cd ..
if [[ ! -e intel-ptl ]]; then
  git clone https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver.git intel-ptl
fi
cd intel-ptl
test -d .git && git diff --quiet && git diff --cached --quiet || { echo "Check the Intel checkout and remove any previous patch first." >&2; false; }
base=$(cat "$PTL_DIR/lib/ptl-base")
git cat-file -e "$base^{commit}" 2>/dev/null || git fetch origin "$base"
git checkout --detach "$base"
git submodule update --init --recursive --depth 1 --jobs 2
git apply --check --index --whitespace=nowarn "$PATCH_FILE"
git apply --index --whitespace=nowarn "$PATCH_FILE"
git diff --cached --shortstat
```

[PTL_PATCH](PTL_PATCH) 指定与 [VERSION](VERSION) 对应的集成补丁。保持 HEAD 指向 [Intel 基线](lib/ptl-base)，补丁保留在暂存区。两个子模块的版本由 Intel 父提交固定。DKMS 会在临时构建目录中应用 IPU7 补丁。

## 2. 初始化环境并编译

在 Intel 源码根目录，以当前源码目录的所有者执行。依赖检查通过时可跳过安装。缺少依赖时，脚本通过 APT 安装依赖和头文件，在本地构建指定版本的 IASL 和媒体工具，并校验 Linux 源码归档。

```bash
source "$PTL_DIR/lib/platforms/ptl.conf"
kernel=$DEFAULT_KERNEL
if ! bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel" --check; then
  bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel"
  bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel" --check
fi
```

检查通过后，执行一次以下编译和打包命令。构建使用隔离的 DKMS 目录，不会向编译机安装驱动。

```bash
sudo bash "$PTL_DIR/build_all.sh" --platform ptl --source-mode patch --kernel "$kernel"
bash "$PTL_DIR/make_package_g300_driver.sh" --platform ptl --source-mode patch --kernel "$kernel"
```

## 3. 校验产物

```bash
(
  set -e
  cd dist/ptl
  name="g300-driver-intel-ptl-v$(cat "$PTL_DIR/VERSION")-k$kernel"
  sha256sum -c "$name.tar.gz.sha256" "$name-source.tar.gz.sha256"
)
```

打包时会自动校验模块、源码记录及 SSDT。确认两份压缩包的 SHA-256 校验均通过。以打包脚本输出的路径为准。只需将运行包 `.tar.gz` 和对应的 `.sha256` 文件复制到[目标机](../../../bin/6.17/README_CN.md)。开发源码包 `-source.tar.gz` 及其校验文件留在编译机上。

`BUILD_INFO` 记录源码指纹，`SOURCE_COMMITS` 记录 Intel 基线及子模块提交。修改源码后，使用 `git add` 暂存再重新编译打包。

源码指纹用于区分构建目录和核对源码。运行包名以完整内核版本结尾，例如 `-k6.17.0-42-generic.tar.gz`。打包脚本会拒绝覆盖同名产物。重复打包时，可在打包命令后加 `--output ../new-dist`，并将校验命令中的 `cd dist/ptl` 改为 `cd ../new-dist`。

如果 Intel 工作区没有其他源码改动，可在其根目录撤销补丁。

```bash
git apply --reverse --index --whitespace=nowarn "$PATCH_FILE"
```

#!/usr/bin/env bash
source "$(dirname -- "$0")/lib/common.sh"
note "安装工具及 $KERNEL 内核和头文件"
sudo apt-get update
sudo apt-get install -y build-essential dkms git ca-certificates curl wget acpica-tools cpio xz-utils zstd kmod meson ninja-build pkg-config gettext libjpeg-dev libudev-dev pciutils rsync python3 patch flex bison bc libelf-dev libssl-dev quilt initramfs-tools grub-common mokutil psmisc i2c-tools "linux-image-$KERNEL" "linux-headers-$KERNEL" "linux-modules-$KERNEL" "linux-modules-extra-$KERNEL"
note "检查并安装 ACPICA iasl 20260408"
bash "$ROOT/lib/build-iasl.sh"
export PATH="/usr/local/bin:$PATH"
if ! { [[ -x /usr/local/bin/v4l2-ctl && -x /usr/local/bin/media-ctl ]] &&
    /usr/local/bin/v4l2-ctl --version | grep -Fq 1.30.1 &&
    /usr/local/bin/media-ctl --version | grep -Fq 1.30.1; }; then
    note "编译安装 v4l-utils 1.30.1"
    tools_dir=$(mktemp -d "$ROOT/work/v4l-utils.XXXXXX")
    bash "$ROOT/lib/build-v4l-utils.sh" "$tools_dir"
fi
note "工具和内核已就绪。继续运行 02-patch.sh。"

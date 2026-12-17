#!/usr/bin/env bash
source "$(dirname -- "$0")/lib/common.sh"
check_only=false
archive=
while (( $# )); do
    case "$1" in
        --check) check_only=true; shift ;;
        --archive)
            [[ $# -ge 2 && -n $2 && -z $archive ]] || { echo '需要一个发布包路径' >&2; exit 2; }
            archive=$2; shift 2 ;;
        *) echo '用法：bash 04-install.sh [--check] [--archive FILE]' >&2; exit 2 ;;
    esac
done
if [[ -n $archive ]]; then
    rel="MAX9296A/$KERNEL/v1.0.09/$PKG.tar.gz"
    expected=$(awk -v file="$rel" '$2 == file {print $1}' "$ROOT/bin/SHA256SUMS")
    [[ $expected =~ ^[[:xdigit:]]{64}$ ]] || { echo "缺少发布包校验记录" >&2; exit 1; }
    stage=$(mktemp -d "$ROOT/work/prebuilt.XXXXXX")
    cp -- "$archive" "$stage/archive.tar.gz"
    echo "$expected  $stage/archive.tar.gz" | sha256sum -c -
    tar -xzf "$stage/archive.tar.gz" -C "$stage"
    cd "$stage/$PKG"
else
    [[ -r "$ROOT/package/copy_to_target_intel.sh" ]] || { echo '请先运行 03-build.sh 或使用 --archive'; exit 1; }
    cd "$ROOT/package"
fi
note "校验安装包、目标内核及 IPU 固件"
bash ./copy_to_target_intel.sh --check
bash "$ROOT/lib/check-ssdt.sh" "$PWD/acpi/img_ssdt.img"
python3 "$PATCHES/verify_modules.py" "$PWD/modules" "$(cat G300_DES)"
echo "14950733edd85288b40b9d049296cfd20fa4d24ff3874ddfd97d282e12831f4b  tgpio/arl-tgpio-init" | sha256sum -c -
fw="$ROOT/lib/firmware/ipu6epmtl_fw.bin"
echo "f6e6e472d52cc0728d7271e148a3ccd9339522444ed198ed989b3281e5edb301  $fw" | sha256sum -c -
if [[ $check_only == true ]]; then note "安装前检查通过。"; exit 0; fi
note "安装固件、驱动及 SSDT，更新 initramfs 和 GRUB"
target=/lib/firmware/intel/ipu/ipu6epmtl_fw.bin
if ! cmp -s "$fw" "$target"; then
    backup=/var/backups/g3xx/firmware-$(date +%Y%m%d-%H%M%S)-$$
    sudo mkdir -p "$backup"
    for file in "$target"*; do
        [[ -e "$file" || -L "$file" ]] && sudo cp -a "$file" "$backup/"
    done
    sudo install -D -m 0644 "$fw" "$target"
fi
sudo bash ./copy_to_target_intel.sh
if [[ -n $archive ]]; then
    ln -s "${stage#"$ROOT/"}/$PKG" "$stage/installed"
    mv -Tf "$stage/installed" "$ROOT/package"
fi
uuid=$(findmnt -no UUID /)
sub="gnulinux-advanced-$uuid"
entry="gnulinux-$KERNEL-advanced-$uuid"
if [[ -n "$uuid" ]] && sudo grep -Fq "'$sub'" /boot/grub/grub.cfg && sudo grep -Fq "'$entry'" /boot/grub/grub.cfg && sudo grub-reboot "$sub>$entry"; then
    note "安装完成。已为下一次启动选择 $KERNEL，现在可运行 sudo reboot。"
else
    note "安装完成。请运行 sudo reboot，并在本系统 GRUB 高级选项中选择 $KERNEL。"
fi

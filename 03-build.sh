#!/usr/bin/env bash
source "$(dirname -- "$0")/lib/common.sh"
[[ -d "$ROOT/source" ]] || { echo '请先运行 02-patch.sh'; exit 1; }
chip=${G300_DES:-9296}
case "$chip" in
    9296) suffix= ;;
    96712) suffix=-max96712 ;;
    *) echo "G300_DES 必须为 9296 或 96712" >&2; exit 2 ;;
esac
PKG+="$suffix"
note "编译目标：MAX$chip，内核 $KERNEL"
archive="$ROOT/downloads/linux-6.17.9.tar.xz"
digest=6d08803b953c509df48d44d3281ed392524321d8bb353eb21c0555790c8f8e06
source "$ROOT/lib/ensure-archive.sh"
ensure_archive "$archive" "$digest" "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.17.9.tar.xz"
note "编译 14 个内核模块并生成安装包"
build=$(mktemp -d "$ROOT/work/build.XXXXXX")
rsync -a --exclude=/out --exclude=/dist --exclude=/.cache "$ROOT/source/" "$build/source/"
(
    cd "$build/source"
    export PATH="/usr/local/bin:$PATH"
    iasl -v | grep -F 'Compiler/Disassembler version 20260408' || {
        echo "需要 iasl 20260408，请先执行 bash 01-tools.sh"
        exit 1
    }
    G300_KERNEL_SOURCE_ARCHIVE="$archive" bash build_all.sh G300_DES="$chip" --kernel "$KERNEL"
    python3 "$PATCHES/verify_modules.py" "out/1.0.09/$KERNEL$suffix/modules" "$chip"
    bash make_package_g300_driver.sh G300_DES="$chip" --kernel "$KERNEL"
)
mkdir "$build/package"
tar -xzf "$build/source/dist/v1.0.9/$PKG.tar.gz" -C "$build/package"
bash "$ROOT/lib/check-ssdt.sh" "$build/package/$PKG/acpi/img_ssdt.img"
ln -s "${build#"$ROOT/"}/package/$PKG" "$build/next"
mv -Tf "$build/next" "$ROOT/package"
note "安装包已生成。继续运行 04-install.sh。"

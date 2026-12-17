#!/usr/bin/env bash
set -Eeuo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
archive="$root/downloads/acpica-unix-20260408.tar.gz"
digest=e66ceb26d6d514ce164fe22f5a4f7ca165cc38349d7a97f41a21f19b364647a2
target=/usr/local/bin/iasl
has_version() {
    [[ -x "$1" ]] && "$1" -v | grep -Eq 'Compiler/Disassembler version 20260408[[:space:]]*$'
}
if has_version "$target"; then
    echo "iasl 20260408 已就绪"
    exit 0
fi
source "$root/lib/ensure-archive.sh"
ensure_archive "$archive" "$digest" "https://downloadmirror.intel.com/917611/acpica-unix-20260408.tar.gz"
mkdir -p "$root/work"
build=$(mktemp -d "$root/work/iasl.XXXXXX")
tar -xzf "$archive" -C "$build" --strip-components=1
make -C "$build/generate/unix" -j4 iasl
binary="$build/generate/unix/bin/iasl"
has_version "$binary" || { echo "iasl 编译结果版本不匹配"; exit 1; }
if [[ -e "$target" || -L "$target" ]]; then
    sudo cp -a "$target" "$build/iasl.previous"
    echo "已备份旧版到 $build/iasl.previous"
fi
sudo install -D -m 0755 "$binary" "$target"
has_version "$target"
"$target" -v

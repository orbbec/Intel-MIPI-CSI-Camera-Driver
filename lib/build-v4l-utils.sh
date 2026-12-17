#!/usr/bin/env bash
set -Eeuo pipefail
build_parent=${1:?Usage: bash 02-build-v4l-utils-1.30.1.sh NEW_BUILD_PARENT}
mkdir -p "$build_parent"
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
archive="$root/downloads/v4l-utils-1.30.1.tar.gz"
digest=3c3c98af5f8053080b3bd38f4b4217969489ea2d911758feb87acf7c31691d02
source "$root/lib/ensure-archive.sh"
ensure_archive "$archive" "$digest" "https://codeload.github.com/gjasny/v4l-utils/tar.gz/9bdabf8793f40e5df74435b2df94b5567b55805d"
cd "$build_parent"
mkdir v4l-utils-1.30.1
tar -xzf "$archive" --strip-components=1 -C v4l-utils-1.30.1
cd v4l-utils-1.30.1
meson setup build --buildtype=release --prefix=/usr/local \
  -Dqv4l2=disabled -Dqvidcap=disabled -Dlibdvbv5=disabled \
  -Dbpf=disabled -Dgconv=disabled
meson compile -C build
sudo meson install -C build
sudo ldconfig
/usr/local/bin/media-ctl --version
/usr/local/bin/v4l2-ctl --version

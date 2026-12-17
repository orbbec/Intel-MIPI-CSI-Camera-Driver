#!/usr/bin/env bash
set -Eeuo pipefail
image=${1:?需要 img_ssdt.img}
chip=$(cat "$(dirname -- "$image")/../G300_DES")
case "$chip" in
    9296) expected=4da7b984807c0af5e3288d6b90d9ef44dc091828f5b4c8760f6ebc6aa6824ef1 ;;
    96712) expected=c2d890450118b8b2f0a14441a422bc9e8a8baffe4d192e99bf3096162ba10c4f ;;
    *) echo "未知 G300_DES：$chip" >&2; exit 1 ;;
esac
name="kernel/firmware/acpi/max${chip}_g3xx.aml"
actual=$(cpio -i --quiet --to-stdout "$name" < "$image" | sha256sum)
[[ ${actual%% *} == "$expected" ]] || { echo "MAX$chip SSDT 校验失败：$name" >&2; exit 1; }
echo "MAX$chip SSDT 校验通过"

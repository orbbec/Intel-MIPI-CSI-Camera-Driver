#!/usr/bin/env bash
set -Eeuo pipefail
patch_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ $# == 1 ]] || { echo "Usage: bash apply_patches.sh CLEAN_PUBLIC_SOURCE" >&2; exit 2; }
src=$(cd -- "$1" && pwd -P)
check_repo() {
    [[ $(git -C "$1" rev-parse HEAD) == "$2" ]] || { echo "Wrong baseline: $1" >&2; exit 1; }
    [[ -z $(git -C "$1" status --porcelain --untracked-files=normal --ignore-submodules=all) ]] || { echo "Source is not clean: $1" >&2; exit 1; }
}
check_repo "$src" 8c83b94a7649f45cfe976c6d42d89662a060019a
check_repo "$src/ipu6-drivers" 504893c3bd71240742be6430a6a46e1f5176a01f
check_repo "$src/ipu7-drivers" 44bbc2de71fe5e7a5a7124d4c5e5900e70e13736
(cd "$patch_dir" && sha256sum -c SHA256SUMS)
git -C "$src" apply --check --index "$patch_dir/intel_mipi_g300_v1.0.09.patch"
git -C "$src/ipu6-drivers" apply --check --index "$patch_dir/intel_ipu6_g300_v1.0.09.patch"
git -C "$src" apply --index "$patch_dir/intel_mipi_g300_v1.0.09.patch"
git -C "$src/ipu6-drivers" apply --index "$patch_dir/intel_ipu6_g300_v1.0.09.patch"
echo '1.0.09 patches applied. Public submodule URLs retained. No modules installed.'

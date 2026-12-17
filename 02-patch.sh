#!/usr/bin/env bash
source "$(dirname -- "$0")/lib/common.sh"
[[ $# == 0 || ( $# == 1 && $1 == --offline ) ]] || { echo "用法：bash 02-patch.sh [--offline]"; exit 2; }
src="$ROOT/source"
if [[ -e "$src" ]]; then
    note "复用已有源码，检查补丁状态"
    for repo in "$src" "$src/ipu6-drivers"; do
        if [[ "$repo" == "$src" ]]; then name=mipi; else name=ipu6; fi
        git -C "$repo" apply --reverse --check --index "$PATCHES/intel_${name}_g300_v1.0.09.patch" || {
            echo "已有 source/ 与本版补丁不匹配，请在新目录运行 02，保留原源码。" >&2
            exit 1
        }
    done
else
    url=https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver.git
    temp=$(mktemp -d "$ROOT/work/source.XXXXXX")
    baseline=8c83b94a7649f45cfe976c6d42d89662a060019a
    restore_repo() {
        local path=$1 name=$2 commit=$3 url=$4 digest=$5
        local pack="$ROOT/downloads/$name.pack"
        git init -q "$path"
        git -C "$path" remote add origin "$url"
        if [[ $mode == --offline ]]; then
            echo "$digest  $pack" | sha256sum -c -
            git -C "$path" index-pack --stdin < "$pack"
            printf '%s\n' "$commit" > "$path/.git/shallow"
        else
            note "从 $url 下载固定提交 $commit"
            local attempt
            for attempt in 1 2 3; do
                if timeout 180 git -C "$path" -c http.version=HTTP/1.1 -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=45 fetch --no-tags --depth=1 --progress origin "$commit"; then break; fi
                if (( attempt == 3 )); then echo "无法从 $url 下载源码，请检查 GitHub 网络连接后重跑 02。"; return 1; fi
                note "传输中断，重试 $((attempt + 1))/3"
                sleep 2
            done
        fi
        git -C "$path" checkout -q --detach "$commit"
    }
    mode=${1:-online}
    restore_repo "$temp" mipi "$baseline" "$url" e87f4685c8887acbb80424ddea9299ecfa22ea56ad19838df68279c108e3fdb4
    git -C "$temp" submodule init
    restore_repo "$temp/ipu6-drivers" ipu6 "$(git -C "$temp" rev-parse HEAD:ipu6-drivers)" "$(git -C "$temp" config submodule.ipu6-drivers.url)" dab7c6ef34b5abd17a4bddee96ba7ac23cba742bedbb5e908761bcfdb3e0ee70
    restore_repo "$temp/ipu7-drivers" ipu7 "$(git -C "$temp" rev-parse HEAD:ipu7-drivers)" "$(git -C "$temp" config submodule.ipu7-drivers.url)" dbda1eae582245d9a6dc7207393c60f994c78fef385da1f750b0aeac476bf7a2
    git -C "$temp" submodule absorbgitdirs
    bash "$PATCHES/apply_patches.sh" "$temp"
    mv -T "$temp" "$src"
fi
note "源码和补丁已就绪。继续运行 03-build.sh。"

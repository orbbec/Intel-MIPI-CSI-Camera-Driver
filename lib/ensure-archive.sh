#!/usr/bin/env bash
# Run in a subshell so cleanup traps stay local to this download.
ensure_archive() (
    set -eu
    archive=$1
    digest=$2
    url=$3
    name=${archive##*/}
    matches() {
        local actual
        actual=$(sha256sum < "$1") && [[ ${actual%% *} == "$digest" ]]
    }

    if [[ -f "$archive" ]]; then
        if matches "$archive"; then
            echo "校验通过，复用 downloads/$name"
            exit 0
        fi
        echo "downloads/$name 校验不符，重新下载"
    fi

    mkdir -p -- "$(dirname -- "$archive")" || exit 1
    tmp=$(mktemp -- "$archive.part.XXXXXX") || exit 1
    trap 'rm -f -- "$tmp"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    echo "下载 $name：$url"
    curl --fail --location --show-error --retry 3 --retry-all-errors \
        --connect-timeout 20 --speed-limit 1024 --speed-time 90 \
        --output "$tmp" "$url" || exit 1
    matches "$tmp" || { echo "$name 下载后 SHA-256 校验失败，请重跑当前步骤" >&2; exit 1; }
    chmod 0644 "$tmp" && mv -fT -- "$tmp" "$archive" || exit 1
    echo "下载并校验通过：downloads/$name"
)

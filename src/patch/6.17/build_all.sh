#!/usr/bin/env bash
# Build a source snapshot in isolated DKMS/source/install trees; never install.
set -Eeuo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$SCRIPT_DIR/lib/common.sh"
release_init_source

usage() {
    cat <<'EOF'
Usage: sudo bash build_all.sh [options]
  --source-mode commit|patch   Committed checkout or staged Intel patch (from Intel root)
  --platform arl|ptl|auto   Target platform (default: detect the local IPU PCI ID)
  --kernel RELEASE         Target kernel (default: the running kernel)
  --kernel-cache FILE      Valid Linux source tar.xz (otherwise find/download it)
  --output DIR             Build directory, replaced on rerun (default: out/PLATFORM/VERSION[-SUFFIX]/KERNEL)
  -h, --help               Show help
EOF
}
TARGET_PLATFORM=auto
KERNEL=$(uname -r)
CACHE= OUTPUT=
while (($#)); do
    case "$1" in
        --source-mode|--platform|--kernel|--kernel-cache|--output)
            [[ $# -ge 2 && -n $2 ]] || release_die "$1 requires a value"
            case "$1" in --source-mode) SOURCE_MODE=$2;; --platform) TARGET_PLATFORM=$2;; --kernel) KERNEL=$2;; --kernel-cache) CACHE=$2;; --output) OUTPUT=$2;; esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; release_die "unknown argument: $1" ;;
    esac
done
[[ $EUID == 0 ]] || release_die 'run with sudo (isolated build only)'
release_select_repo
if [[ $SOURCE_MODE == patch && $TARGET_PLATFORM == auto ]]; then TARGET_PLATFORM=ptl; fi
release_load_platform "$TARGET_PLATFORM"
[[ $KERNEL =~ $KERNEL_PATTERN && $(uname -m) == x86_64 ]] || release_die "unsupported kernel/architecture for $PLATFORM: $KERNEL / $(uname -m)"
release_need_commands git dkms tar xz zstd modinfo sha256sum make gcc realpath
[[ -f /lib/modules/$KERNEL/build/Makefile ]] || release_die "missing headers for $KERNEL"
TARGET_CONFIG=$(release_kernel_config "$KERNEL") ||
    release_die "missing target kernel config; run bash setup_build_env.sh --platform $PLATFORM --kernel $KERNEL"
grep -Eq '^CONFIG_I2C_ATR=(m|y)$' "$TARGET_CONFIG" || release_die 'target kernel must provide CONFIG_I2C_ATR=m/y'
release_check_kernel_compiler "$TARGET_CONFIG" || release_die 'target kernel compiler unavailable'
release_select_source
for sub in ipu6-drivers ipu7-drivers; do
    expected=$(git_repo rev-parse "$COMMIT:$sub")
    actual=$(git -c safe.directory="$REPO/$sub" -C "$REPO/$sub" rev-parse HEAD)
    [[ $actual == "$expected" ]] || release_die "$sub differs from the parent gitlink; initialize submodules first"
    git -c safe.directory="$REPO/$sub" -C "$REPO/$sub" diff --quiet
    git -c safe.directory="$REPO/$sub" -C "$REPO/$sub" diff --cached --quiet
done

KERNEL_BASE=${KERNEL%%-*}
[[ $KERNEL_BASE =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || release_die "cannot determine upstream Linux version from $KERNEL"
MAJOR=${BASH_REMATCH[1]} MINOR=${BASH_REMATCH[2]} PATCH=${BASH_REMATCH[3]}
PREFIX="linux-$MAJOR.$MINOR"
if ((10#$PATCH != 0)); then PREFIX+=".$PATCH"; fi
if [[ -z $CACHE ]]; then
    for candidate in "$REPO/.cache/g300-driver/$PREFIX.tar.xz" "/usr/src/ipu-camera-sensor-$VERSION/$PREFIX.tar.xz"; do
        if [[ -f $candidate ]]; then CACHE=$candidate; break; fi
    done
    if [[ -z $CACHE ]]; then
        release_need_commands curl
        mkdir -p "$REPO/.cache/g300-driver"
        CACHE="$REPO/.cache/g300-driver/$PREFIX.tar.xz"
        download=$(mktemp "$REPO/.cache/g300-driver/$PREFIX.download.XXXXXXXX")
        if ! curl --fail --location --retry 3 --proto '=https' --tlsv1.2 \
            "https://cdn.kernel.org/pub/linux/kernel/v$MAJOR.x/$PREFIX.tar.xz" -o "$download"; then
            rm -f -- "$download"; release_die "Linux source download failed: $PREFIX"
        fi
        xz -t "$download" || { rm -f -- "$download"; release_die 'downloaded source archive failed xz validation'; }
        mv -- "$download" "$CACHE"
    fi
fi
CACHE=$(realpath -e -- "$CACHE")
if [[ $PREFIX == linux-6.17 ]]; then
    source "$SCRIPT_DIR/lib/versions.conf"
    printf '%s  %s\n' "$LINUX_6_17_SHA256" "$CACHE" | sha256sum -c -
else
    xz -t "$CACHE"
fi
tar -tJf "$CACHE" "$PREFIX/drivers/media/pci/intel/ipu-bridge.c" >/dev/null
OUTPUT=${OUTPUT:-"$DEFAULT_BUILD"}
if [[ -n $BUILD_SUFFIX && $(realpath -m -- "$OUTPUT") == "$(realpath -m -- "$REPO/out/$PLATFORM/$VERSION/$KERNEL")" ]]; then
    release_die 'refusing to overwrite the legacy release directory'
fi
if [[ -f $OUTPUT/BUILD_INFO ]]; then
    grep -Fxq "source_commit=$COMMIT" "$OUTPUT/BUILD_INFO" || release_die 'output belongs to another commit'
    if [[ $SOURCE_MODE == patch ]]; then
        grep -Fxq "source_id=$SOURCE_ID" "$OUTPUT/BUILD_INFO" || release_die 'output belongs to another patch'
    fi
fi
mkdir -p "$OUTPUT/modules"
OUTPUT=$(realpath -- "$OUTPUT")
# A failed rebuild must not retain the previous build's success/checksum markers.
rm -f -- "$OUTPUT/BUILD_SUCCESS" "$OUTPUT/SHA256SUMS"
WORK=$(mktemp -d /var/tmp/g300-release-build.XXXXXXXX)
trap 'rc=$?; if ((rc)); then echo "Build failed; retained work: $WORK; log: $OUTPUT/build.log" >&2; else rm -rf -- "$WORK"; fi' EXIT
SNAPSHOT=$WORK/snapshot
mkdir -p "$SNAPSHOT"
if [[ $SOURCE_MODE == patch ]]; then
    git_repo checkout-index --all --prefix="$SNAPSHOT/"
    (cd "$TOOLS"; cp --parents -- "${TOOL_FILES[@]}" "$SNAPSHOT/")
    [[ $(release_patch_hash) == "$SOURCE_ID" ]] || release_die 'source changed during export'
else
    git_repo archive "$COMMIT" | tar -xf - -C "$SNAPSHOT"
fi
{
    printf 'parent %s\n' "$COMMIT"
    for sub in ipu6-drivers ipu7-drivers; do
        revision=$(git_repo rev-parse "$COMMIT:$sub")
        printf '%s %s\n' "$sub" "$revision"
        mkdir -p "$SNAPSHOT/$sub"
        git -c safe.directory="$REPO/$sub" -C "$REPO/$sub" archive "$revision" | tar -xf - -C "$SNAPSHOT/$sub"
    done
} > "$OUTPUT/SOURCE_COMMITS"
tar -czf "$OUTPUT/source.tar.gz" -C "$SNAPSHOT" .
printf '%s\n' "$VERSION" > "$OUTPUT/VERSION"
printf '%s\n' "$KERNEL" > "$OUTPUT/KERNEL_VERSION"
printf '%s\n' x86_64 > "$OUTPUT/ARCH"
printf '%s\n' "$PLATFORM" > "$OUTPUT/PLATFORM"
printf '%s\n' "${MODULES[@]}" > "$OUTPUT/MODULES"

# Alter only the temporary snapshot; source.tar.gz preserves committed contents.
if [[ $PLATFORM == ptl ]]; then
    printf '\nCFLAGS_max96724.o += -DCONFIG_ORBBEC_PTL_TGPIO_ONLY=1\n' >> "$SNAPSHOT/drivers/media/i2c/maxim-serdes/Makefile"
fi
BUILD_NAME="g300-$PLATFORM-build-${COMMIT:0:12}-$$"
sed -i "s/^PACKAGE_NAME=.*/PACKAGE_NAME=\"$BUILD_NAME\"/; s/^AUTOINSTALL=.*/AUTOINSTALL=\"no\"/" "$SNAPSHOT/dkms.conf"
cp -- "$CACHE" "$SNAPSHOT/$PREFIX.tar.xz"
{
    printf '#!/usr/bin/env bash\nset -Eeuo pipefail\n'
    printf 'prefix=%q\ndestination=%q\n' "$PREFIX" "$MAJOR.$MINOR.0"
    cat <<'EOF'
members=()
for member in "$@"; do members+=("$prefix/$member"); done
if ((${#members[@]})); then
    tar -xJf "$prefix.tar.xz" --transform="s,^${prefix//./\\.}/,$destination/," -- "${members[@]}"
fi
EOF
} > "$SNAPSHOT/dkms-kernel-source.sh"
chmod +x "$SNAPSHOT/dkms-kernel-source.sh"
mkdir -p "$WORK/dkms" "$WORK/sources" "$WORK/install"
DKMS_ARGS=(--dkmstree "$WORK/dkms" --sourcetree "$WORK/sources" --installtree "$WORK/install")
{
    dkms add "$SNAPSHOT" "${DKMS_ARGS[@]}"
    dkms build -m "$BUILD_NAME" -v "$VERSION" -k "$KERNEL" \
        --kernelsourcedir "/lib/modules/$KERNEL/build" "${DKMS_ARGS[@]}"
} 2>&1 | tee "$OUTPUT/build.log"
printf 'module\tfile\tsrcversion\tversion\tvermagic\n' > "$OUTPUT/MODULE_INFO.tsv"
for module in "${MODULES[@]}"; do
    mapfile -t matches < <(find "$WORK/dkms/$BUILD_NAME/$VERSION/$KERNEL" -type f \
        \( -name "$module.ko" -o -name "$module.ko.zst" -o -name "$module.ko.xz" \))
    ((${#matches[@]} == 1)) || release_die "expected one built $module; found ${#matches[@]}"
    raw=$WORK/$module.ko
    case ${matches[0]} in
        *.zst) zstd -dq -c "${matches[0]}" > "$raw" ;;
        *.xz) xz -dc "${matches[0]}" > "$raw" ;;
        *) cp -- "${matches[0]}" "$raw" ;;
    esac
    vermagic=$(modinfo -F vermagic "$raw")
    [[ ${vermagic%% *} == "$KERNEL" ]] || release_die "vermagic mismatch for $module"
    zstd -f -q -19 "$raw" -o "$OUTPUT/modules/$module.ko.zst"
    printf '%s\t%s\t%s\t%s\t%s\n' "$module" "modules/$module.ko.zst" \
        "$(modinfo -F srcversion "$raw")" "$(modinfo -F version "$raw")" "$vermagic" >> "$OUTPUT/MODULE_INFO.tsv"
done
[[ $(modinfo -F version "$OUTPUT/modules/g3xx.ko.zst") == "$VERSION" ]] || release_die 'built G3xx version differs from VERSION'
{
    printf 'platform=%s\nsource_commit=%s\n' "$PLATFORM" "$COMMIT"
    printf 'driver_version=%s\nkernel=%s\narch=x86_64\n' "$VERSION" "$KERNEL"
    printf 'source_mode=%s\nsource_id=%s\n' "$SOURCE_MODE" "$SOURCE_ID"
    printf 'built_utc=%s\n' "$(date -u +%FT%TZ)"
    printf 'kernel_cache_sha256=%s\n' "$(sha256sum "$CACHE" | cut -d' ' -f1)"
    printf 'compiler=%s\n' "$(gcc --version | head -n1)"
    echo 'installed=no; reboot_tested=no; existing_DKMS_unchanged=yes'
} > "$OUTPUT/BUILD_INFO"
touch "$OUTPUT/BUILD_SUCCESS"
(cd "$OUTPUT"; find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
echo "Build-only output: $OUTPUT"

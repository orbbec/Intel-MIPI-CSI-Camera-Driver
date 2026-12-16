#!/usr/bin/env bash
# Package one completed source snapshot; keep developer archives separate.
set -Eeuo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$SCRIPT_DIR/lib/common.sh"
release_init_source

usage() {
    cat <<'EOF'
Usage: bash make_package_g300_driver.sh [options]
  --source-mode commit|patch   Committed checkout or staged Intel patch (from Intel root)
  --platform arl|ptl|auto   Platform (default: detect the local IPU PCI ID)
  --kernel RELEASE         Build kernel (default: the running kernel)
  --build-dir DIR          Completed build directory
  --output DIR             Distribution parent; use a fresh directory for repeat patch builds (default: dist/PLATFORM)
  -h, --help               Show help
EOF
}
TARGET_PLATFORM=auto
KERNEL=$(uname -r)
BUILD='' DIST=''
while (($#)); do
    case "$1" in
        --source-mode|--platform|--kernel|--build-dir|--output)
            [[ $# -ge 2 && -n $2 ]] || release_die "$1 requires a value"
            case "$1" in
                --source-mode) SOURCE_MODE=$2;;
                --platform) TARGET_PLATFORM=$2;;
                --kernel) KERNEL=$2;;
                --build-dir) BUILD=$2;;
                --output) DIST=$2;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; release_die "unknown argument: $1" ;;
    esac
done
release_select_repo
if [[ $SOURCE_MODE == patch && $TARGET_PLATFORM == auto ]]; then TARGET_PLATFORM=ptl; fi
release_load_platform "$TARGET_PLATFORM"
release_need_commands git tar iasl cpio sha256sum python3 modinfo realpath
release_select_source
BUILD=$(realpath -e -- "${BUILD:-$DEFAULT_BUILD}")
[[ -f $BUILD/BUILD_SUCCESS ]] || release_die "build has no BUILD_SUCCESS: $BUILD"
(cd "$BUILD"; sha256sum -c SHA256SUMS)
[[ $(< "$BUILD/PLATFORM") == "$PLATFORM" ]] || release_die 'build platform differs from requested platform'
[[ $(< "$BUILD/VERSION") == "$VERSION" ]] || release_die 'build VERSION differs from requested source'
[[ $(< "$BUILD/KERNEL_VERSION") == "$KERNEL" ]] || release_die 'build kernel differs from requested kernel'
[[ $(awk '$1=="parent" {print $2}' "$BUILD/SOURCE_COMMITS") == "$COMMIT" ]] ||
    release_die 'build commit differs from requested source'
for entry in "source_mode=$SOURCE_MODE" "source_id=$SOURCE_ID"; do
    grep -Fxq "$entry" "$BUILD/BUILD_INFO" || release_die "stale build, expected $entry"
done
[[ $(< "$BUILD/ARCH") == x86_64 ]] || release_die 'unsupported build architecture'
diff -u <(printf '%s\n' "${MODULES[@]}") "$BUILD/MODULES" || release_die 'build module list differs from platform profile'
NAME="g300-driver-intel-$PLATFORM-v$VERSION-k$KERNEL$PACKAGE_SUFFIX"
# A script-only candidate may reuse a release's binary modules. Keep both
# archives and the extracted directory distinct from that release.
if grep -q '^candidate_source_sha256=' "$BUILD/BUILD_INFO"; then
    snapshot=$(sha256sum "$BUILD/source.tar.gz")
    snapshot=${snapshot%% *}
    [[ $(sed -n 's/^candidate_source_sha256=//p' "$BUILD/BUILD_INFO") == "$snapshot" ]] ||
        release_die 'candidate source snapshot differs from BUILD_INFO'
    NAME+="-candidate-${snapshot:0:12}"
fi
DIST=${DIST:-"$REPO/dist/$PLATFORM"}
mkdir -p "$DIST"
DIST=$(realpath -- "$DIST")
outputs=('' .tar.gz .tar.gz.sha256 -source.tar.gz -source.tar.gz.sha256)
if [[ $SOURCE_MODE == patch ]]; then
    for suffix in "${outputs[@]}"; do
        path=$DIST/$NAME$suffix
        [[ ! -e $path && ! -L $path ]] || release_die "Already exists: $path. Use --output with a new directory."
    done
fi
WORK=$(mktemp -d "$DIST/.g300-package.XXXXXXXX")
trap 'rm -rf -- "$WORK"' EXIT
mkdir -p "$WORK/source" "$WORK/$NAME/modules" "$WORK/$NAME/acpi" "$WORK/$NAME/lib/platforms" "$WORK/initrd/kernel/firmware/acpi" "$WORK/developer"
tar -xzf "$BUILD/source.tar.gz" -C "$WORK/source"
if [[ $PLATFORM == ptl && ! -f $WORK/source/copy_to_target_intel_nomtd.sh ]]; then
    release_die 'rebuild from a source snapshot that supports both PTL metadata modes'
fi
# Use the build snapshot for every shipped script and profile.
for item in VERSION KERNEL_VERSION ARCH PLATFORM MODULES MODULE_INFO.tsv BUILD_INFO SOURCE_COMMITS; do
    cp -a -- "$BUILD/$item" "$WORK/$NAME/"
done
for module in "${MODULES[@]}"; do
    [[ $(modinfo -F name "$BUILD/modules/$module.ko.zst") == "${module//-/_}" ]] || release_die "module identity mismatch: $module"
    [[ $(modinfo -F vermagic "$BUILD/modules/$module.ko.zst") == "$KERNEL "* ]] || release_die "module vermagic mismatch: $module"
    [[ -n $(modinfo -F srcversion "$BUILD/modules/$module.ko.zst") ]] || release_die "missing module srcversion: $module"
    cp -- "$BUILD/modules/$module.ko.zst" "$WORK/$NAME/modules/"
done
[[ $(modinfo -F version "$BUILD/modules/g3xx.ko.zst") == "$VERSION" ]] || release_die 'G3xx version mismatch'
cp -- "$WORK/source/copy_to_target_intel.sh" "$WORK/$NAME/"
cp -- "$WORK/source/lib/common.sh" "$WORK/$NAME/lib/"
cp -- "$WORK/source/lib/platforms/$PLATFORM.conf" "$WORK/$NAME/lib/platforms/"
if [[ $PLATFORM == ptl ]]; then
    cp -- "$WORK/source/copy_to_target_intel_nomtd.sh" "$WORK/$NAME/copy_to_target_intel_nomtd.sh"
    cp -- "$WORK/source/reconnect.sh" "$WORK/$NAME/"
    cp -- "$WORK/source/ipu7-drivers/LICENSE" "$WORK/$NAME/COPYING.GPL-2.0"
    [[ $(modinfo -F orbbec_trigger_source "$WORK/$NAME/modules/max96724.ko.zst") == ptl-tgpio-only ]] ||
        release_die 'Rebuild the PTL modules with TGPIO-only hardware trigger support.'
else
    cp -- "$WORK/source/verify.sh" "$WORK/source/script/release/setup_media.sh" "$WORK/source/script/release/preview.sh" "$WORK/$NAME/"
    cp -- "$WORK/source/script/g3xx/setup_g3xx_pipeline_phys.sh" "$WORK/source/script/g3xx/.g300_media_discovery.sh" "$WORK/$NAME/lib/"
fi
python3 - "$WORK/source/G300_PACKAGE_README_CN.md" "$WORK/$NAME/README_CN.md" "$PLATFORM" "$KERNEL" "$VERSION" "$NAME" <<'PY'
import pathlib, sys
source, target, platform, kernel, version, package = sys.argv[1:]
text = pathlib.Path(source).read_text()
if platform == "arl":
    text += "\n" + (pathlib.Path(source).parent / "script/release/arl-preview.md").read_text()
for key, value in {"PLATFORM": platform, "KERNEL": kernel, "VERSION": version, "PACKAGE": package}.items():
    text = text.replace(f"@{key}@", value)
pathlib.Path(target).write_text(text)
PY
iasl_flags=()
if [[ $PLATFORM == ptl ]]; then
    iasl_flags=(-D PTL_FOUR_LINK_ROUTING -D PTL_CAMERA_TGPIO)
    cp "$WORK/source/make_package_g300_driver.sh" "$WORK/developer/package-j2.sh"
fi
# IASL outputs remain with the developer archive; only the newc image is deployed.
cp -a -- "$WORK/source/acpi" "$WORK/acpi"
AML="${ASL_SOURCE%.asl}.aml"
build_ssdt() {
    local image=$1 log=$2 table=$3
    shift 3
    if [[ $PLATFORM == ptl ]]; then
        printf 'iasl %s -li %s # %s\n' "$*" "$(basename -- "$ASL_SOURCE")" "$image" \
            >> "$WORK/developer/SSDT_BUILD"
    fi
    (cd "$WORK/$(dirname -- "$ASL_SOURCE")"; iasl "$@" -li "$(basename -- "$ASL_SOURCE")") \
        2>&1 | tee "$WORK/developer/$log"
    [[ -s $WORK/$AML ]] || release_die 'IASL produced no AML'
    cp -- "$WORK/$AML" "$WORK/developer/$table"
    cp -- "$WORK/$AML" "$WORK/initrd/kernel/firmware/acpi/"
    (cd "$WORK/initrd"; find kernel -print0 | LC_ALL=C sort -z | cpio --null --create --format=newc) \
        > "$WORK/$NAME/acpi/$image"
}

if [[ $PLATFORM == ptl ]]; then
    build_ssdt img_ssdt_nomtd.img iasl-nomtd.log "nomtd-${AML##*/}" "${iasl_flags[@]}"
    iasl_flags+=(-D PTL_EMB8_CONFIG)
fi
build_ssdt img_ssdt.img iasl.log "${AML##*/}" "${iasl_flags[@]}"
iasl -v > "$WORK/developer/IASL_VERSION"
cp -- "$BUILD/build.log" "$BUILD/SOURCE_COMMITS" "$BUILD/BUILD_INFO" "$BUILD/MODULE_INFO.tsv" "$BUILD/VERSION" "$BUILD/KERNEL_VERSION" "$BUILD/PLATFORM" "$WORK/developer/"
cp -- "$BUILD/SHA256SUMS" "$WORK/developer/BUILD_OUTPUT_SHA256SUMS"
mv -- "$WORK/developer" "$WORK/source/BUILD_RECORDS"
chmod +x "$WORK/$NAME/"*.sh "$WORK/$NAME/lib/"*.sh
(cd "$WORK/$NAME"; find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
release_check_package "$WORK/$NAME"
# Finish all archives before replacing any existing release artifacts.
tar -czf "$WORK/$NAME.tar.gz" -C "$WORK" "$NAME"
tar -czf "$WORK/$NAME-source.tar.gz" --transform="s,^source,$NAME-source," -C "$WORK" source
(
    cd "$WORK"
    sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256"
    sha256sum "$NAME-source.tar.gz" > "$NAME-source.tar.gz.sha256"
)
if [[ $SOURCE_MODE != patch ]]; then
    rm -rf -- "${DIST:?}/${NAME:?}"
fi
for suffix in "${outputs[@]}"; do
    file=$NAME$suffix
    if [[ $SOURCE_MODE == patch ]]; then
        mv -nT -- "$WORK/$file" "$DIST/$file"
        [[ ! -e $WORK/$file ]] || release_die "Refusing to overwrite $DIST/$file"
    else
        mv -fT -- "$WORK/$file" "$DIST/$file"
    fi
done
echo "Runtime package: $DIST/$NAME.tar.gz"
echo "Developer source/log archive: $DIST/$NAME-source.tar.gz"

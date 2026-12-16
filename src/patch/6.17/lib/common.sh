#!/usr/bin/env bash
# Shared helpers. Sourcing this file does not inspect or change the machine.

release_die() { printf 'G300 release: %s\n' "$*" >&2; exit 1; }

release_need_commands() {
    local command
    for command in "$@"; do
        command -v "$command" >/dev/null || release_die "missing command: $command"
    done
}

release_library_dir() {
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P
}

release_repo_root() {
    cd -- "$(release_library_dir)/.." && pwd -P
}

release_detect_platform() {
    local device vendor id found=''
    for device in /sys/bus/pci/devices/*; do
        [[ -f $device/vendor && -f $device/device ]] || continue
        vendor=$(< "$device/vendor")
        id=$(< "$device/device")
        case "$vendor:$id" in
            0x8086:0x7d19) id=arl ;;
            0x8086:0xb05d) id=ptl ;;
            *) continue ;;
        esac
        [[ -z $found || $found == "$id" ]] || release_die 'multiple supported IPU platforms found; use --platform'
        found=$id
    done
    [[ -n $found ]] || release_die 'cannot detect ARL/IPU6 or PTL/IPU7; specify --platform arl or --platform ptl'
    printf '%s\n' "$found"
}

release_load_platform() {
    local requested=${1:-auto} profile
    if [[ $requested == auto ]]; then requested=$(release_detect_platform); fi
    case "$requested" in arl|ptl) ;; *) release_die "unsupported platform: $requested" ;; esac
    profile="$(release_library_dir)/platforms/$requested.conf"
    [[ -f $profile ]] || release_die "missing platform profile: $profile"
    # Profiles are shipped with the source/package, not generated from user input.
    source "$profile"
    [[ $PLATFORM == "$requested" && ${#MODULES[@]} == 13 ]] || release_die "invalid profile: $profile"
}

# Read the incoming modules first. The old modules.dep may omit unresolved
# dependencies, so follow each file's own depends field without loading it.
release_check_module_deps() {
    local kernel=$1 dir=$2 module file deps dep name path i
    local -A seen=()
    local -a queue=() names=() missing=()
    for module in "${MODULES[@]}"; do
        seen[${module//-/_}]=1
        queue+=("$dir/$module.ko.zst")
    done
    for ((i=0; i<${#queue[@]}; i++)); do
        file=${queue[i]}
        deps=$(modinfo -F depends "$file") || release_die "Cannot read dependencies of $file"
        IFS=, read -r -a names <<< "$deps"
        for dep in "${names[@]}"; do
            name=${dep//-/_}
            [[ -z $name || ${seen[$name]+yes} ]] && continue
            seen[$name]=1
            if ! path=$(modinfo -k "$kernel" -n "$dep" 2>/dev/null); then
                missing+=("$dep")
            elif [[ $path == '(builtin)' ]]; then
                continue
            elif [[ -f $path ]]; then
                queue+=("$path")
            else
                missing+=("$dep")
            fi
        done
    done
    if ((${#missing[@]})); then
        printf 'Missing kernel dependencies for %s: %s\n' "$kernel" "${missing[*]}" >&2
        release_die "Install the missing modules and retry --check. On Ubuntu: sudo apt-get install linux-modules-extra-$kernel"
    fi
}

# Build hosts need target headers, not a booted/installed target kernel image.
# Optional roots keep this helper testable without altering /boot or /lib/modules.
release_kernel_config() {
    local kernel=$1 modules_root=${2:-/lib/modules} boot_root=${3:-/boot}
    local candidate
    for candidate in "$modules_root/$kernel/build/.config" "$boot_root/config-$kernel"; do
        if [[ -r $candidate ]]; then printf '%s\n' "$candidate"; return 0; fi
    done
    return 1
}

release_check_kernel_compiler() {
    local config=$1 compiler
    compiler=$(sed -n 's/^CONFIG_CC_VERSION_TEXT=".*gcc-\([0-9][0-9]*\).*$/gcc-\1/p' "$config")
    if [[ -z $compiler ]]; then
        echo "Cannot identify GCC from $config; prepare the matching kernel toolchain manually." >&2
        return 1
    fi
    if ! command -v "$compiler" >/dev/null; then
        echo "Missing target kernel compiler: $compiler" >&2
        return 1
    fi
    printf 'Target compiler: %s\n' "$(command -v "$compiler")"
}

# Bootstrap tools stay inside this checkout, including under sudo's reset PATH.
# Called only by source-repository build/package entry points, never installers.
release_use_build_tools() {
    local bin
    bin="${REPO:-$(release_repo_root)}/.cache/build-env/prefix/bin"
    [[ ! -d $bin ]] || export PATH="$bin:$PATH"
}

# Only build and packaging entry points select a source checkout.
release_init_source() {
    TOOLS=$(release_repo_root)
    SOURCE_MODE=commit
    if [[ -f $TOOLS/PTL_PATCH ]]; then SOURCE_MODE=patch; fi
}

git_repo() { git -c safe.directory="$REPO" -C "$REPO" "$@"; }

release_select_repo() {
    case "$SOURCE_MODE" in
        commit) REPO=$TOOLS ;;
        patch) REPO=$(pwd -P) ;;
        *) release_die 'select --source-mode commit or patch' ;;
    esac
    release_use_build_tools
}

release_patch_hash() {
    # The build and runtime scripts live outside Intel's checkout. Include them in the ID.
    {
        git_repo ls-files --stage -z
        (cd "$TOOLS"; sha256sum -- "${TOOL_FILES[@]}")
    } | sha256sum | cut -d' ' -f1
}

release_select_source() {
    COMMIT=$(git_repo rev-parse HEAD)
    PACKAGE_SUFFIX=''
    git_repo diff --quiet || release_die 'unstaged source changes; stage or restore them first'
    if [[ $SOURCE_MODE == patch ]]; then
        [[ $PLATFORM == ptl && $COMMIT == "$(< "$TOOLS/lib/ptl-base")" ]] ||
            release_die 'patch mode requires the pinned Intel PTL checkout'
        git_repo diff --cached --quiet -- .gitmodules ipu6-drivers ipu7-drivers ||
            release_die 'keep the original Intel submodule revisions and URLs'
        VERSION=$(git_repo show :VERSION | tr -d '\r\n') || release_die 'apply the patch with git apply --index'
        [[ $VERSION == "$(< "$TOOLS/VERSION")" ]] || release_die 'patch and build tools have different versions'
        git_repo cat-file -e :drivers/media/i2c/g3xx.c || release_die 'missing staged G3xx driver'
        mapfile -t TOOL_FILES < "$TOOLS/lib/ptl-tools.list"
        SOURCE_ID=$(release_patch_hash)
        BUILD_SUFFIX="-patch-${SOURCE_ID:0:12}"
    else
        git_repo diff --cached --quiet || release_die 'commit changes before building a release'
        VERSION=$(git_repo show "$COMMIT:VERSION" | tr -d '\r\n')
        SOURCE_ID=$COMMIT
        # Reserve the plain PTL package name for the public patch build.
        if [[ $PLATFORM == ptl ]]; then
            PACKAGE_SUFFIX="-dev-${COMMIT:0:12}"
        fi
        BUILD_SUFFIX=$PACKAGE_SUFFIX
    fi
    [[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || release_die "invalid VERSION: $VERSION"
    DEFAULT_BUILD="$REPO/out/$PLATFORM/$VERSION$BUILD_SUFFIX/$KERNEL"
}

# The internal runtime diagnostic reuses these records and extracted SSDTs.
# Invoke through release_check_package to isolate the directory and EXIT trap.
release_validate_package() {
    local required file module module_file parent entry snapshot vermagic srcversion version table_name ssdt aml
    release_load_platform "$(tr -d '\r\n' < "$PACKAGE/PLATFORM")"
    cd -- "$PACKAGE"
    release_need_commands sha256sum modinfo cpio awk sort cmp mktemp wc head grep tr od
    VERIFY_WORK=$(mktemp -d)
    trap 'rm -rf -- "$VERIFY_WORK"' EXIT
    SSDT_IMAGES=(acpi/img_ssdt.img)
    if [[ $PLATFORM == ptl ]]; then
        [[ -s copy_to_target_intel_nomtd.sh ]] || release_die 'Missing PTL first-row installer.'
        [[ $(modinfo -F orbbec_trigger_source modules/max96724.ko.zst) == ptl-tgpio-only ]] ||
            release_die 'PTL runtime requires the TGPIO-only MAX96724 module.'
        SSDT_IMAGES+=(acpi/img_ssdt_nomtd.img)
    fi
    required=(ARCH BUILD_INFO KERNEL_VERSION MODULES MODULE_INFO.tsv PLATFORM README_CN.md
              SOURCE_COMMITS VERSION copy_to_target_intel.sh
              lib/common.sh "lib/platforms/$PLATFORM.conf" "${SSDT_IMAGES[@]}")
    if [[ $PLATFORM == ptl ]]; then
        required+=(copy_to_target_intel_nomtd.sh reconnect.sh COPYING.GPL-2.0)
    else
        required+=(verify.sh setup_media.sh preview.sh lib/setup_g3xx_pipeline_phys.sh lib/.g300_media_discovery.sh)
    fi
    for module in "${MODULES[@]}"; do required+=("modules/$module.ko.zst"); done
    for file in SHA256SUMS "${required[@]}"; do
        [[ -f $file && ! -L $file && -s $file ]] || release_die "Missing or invalid package file: $file"
    done
    # Checking only the listed hashes misses files omitted during packaging.
    printf './%s\n' "${required[@]}" | LC_ALL=C sort > "$VERIFY_WORK/required"
    awk '{print $2}' SHA256SUMS | LC_ALL=C sort > "$VERIFY_WORK/listed"
    cmp -s "$VERIFY_WORK/required" "$VERIFY_WORK/listed" || release_die 'Incomplete or unexpected SHA256SUMS entries.'
    sha256sum -c SHA256SUMS
    EXPECTED_KERNEL=$(tr -d '\r\n' < KERNEL_VERSION)
    EXPECTED_ARCH=$(tr -d '\r\n' < ARCH)
    EXPECTED_VERSION=$(tr -d '\r\n' < VERSION)
    [[ -n $EXPECTED_KERNEL && -n $EXPECTED_ARCH && -n $EXPECTED_VERSION ]] ||
        release_die 'Empty kernel, architecture or driver version.'

    # MODULES is a line-oriented package manifest; MODULES[] is the platform profile.
    mapfile -t PACKAGE_MODULES < MODULES
    [[ ${#PACKAGE_MODULES[@]} == 13 ]] || release_die 'MODULES must list exactly 13 modules.'
    for module in "${PACKAGE_MODULES[@]}"; do
        [[ $module =~ ^[a-zA-Z0-9_-]+$ ]] || release_die "Invalid module name: $module"
    done
    [[ $(printf '%s\n' "${PACKAGE_MODULES[@]}" | sort -u | wc -l) == 13 ]] ||
        release_die 'Duplicate module names in MODULES.'
    [[ $(printf '%s\n' "${PACKAGE_MODULES[@]}" | LC_ALL=C sort) == \
       $(printf '%s\n' "${MODULES[@]}" | LC_ALL=C sort) ]] ||
        release_die 'MODULES does not match this platform profile.'
    awk '
        NF != 2 || $2 !~ /^[0-9a-f]+$/ || length($2) != 40 { exit 1 }
        $1 != "parent" && $1 != "ipu6-drivers" && $1 != "ipu7-drivers" { exit 1 }
        seen[$1]++ { exit 1 }
        END { if (NR != 3 || !seen["parent"] || !seen["ipu6-drivers"] || !seen["ipu7-drivers"]) exit 1 }
    ' SOURCE_COMMITS || release_die 'SOURCE_COMMITS must contain parent and both fixed submodule commits.'

    parent=$(awk '$1=="parent" {print $2}' SOURCE_COMMITS)
    for entry in "platform=$PLATFORM" "source_commit=$parent" "driver_version=$EXPECTED_VERSION" \
                 "kernel=$EXPECTED_KERNEL" "arch=$EXPECTED_ARCH"; do
        awk -F= -v expected="$entry" '$1==key {n++; if ($0!=expected) exit 1} END {if(n!=1) exit 1}' \
            key="${entry%%=*}" BUILD_INFO || release_die "BUILD_INFO mismatch: $entry"
    done
    if grep -q '^candidate_source_sha256=' BUILD_INFO; then
        snapshot=$(sed -n 's/^candidate_source_sha256=//p' BUILD_INFO)
        [[ $snapshot =~ ^[0-9a-f]{64}$ ]] || release_die 'Invalid candidate source SHA256.'
        printf 'Candidate %s (module source: %s)\n' "${snapshot:0:12}" "$parent"
    fi
    printf 'module\tfile\tsrcversion\tversion\tvermagic\n' > "$VERIFY_WORK/modules.tsv"
    for module in "${PACKAGE_MODULES[@]}"; do
        module_file="modules/$module.ko.zst"
        [[ -s $module_file ]] || release_die "Missing packaged module: $module_file"
        [[ $(modinfo -F name "$module_file") == "${module//-/_}" ]] ||
            release_die "Wrong module identity: $module_file"
        vermagic=$(modinfo -F vermagic "$module_file")
        srcversion=$(modinfo -F srcversion "$module_file")
        version=$(modinfo -F version "$module_file")
        [[ $vermagic == "$EXPECTED_KERNEL "* ]] || release_die "Wrong vermagic: $module_file"
        [[ -n $srcversion ]] || release_die "Missing srcversion: $module_file"
        printf '%s\t%s\t%s\t%s\t%s\n' "$module" "$module_file" "$srcversion" "$version" "$vermagic" >> "$VERIFY_WORK/modules.tsv"
    done
    cmp -s MODULE_INFO.tsv "$VERIFY_WORK/modules.tsv" || release_die 'MODULE_INFO.tsv differs from packaged modules.'
    [[ $(modinfo -F version modules/g3xx.ko.zst) == "$EXPECTED_VERSION" ]] ||
        release_die 'Packaged g3xx version does not match VERSION.'

    table_name=${ASL_SOURCE##*/}
    aml_path="kernel/firmware/acpi/${table_name%.asl}.aml"
    printf '%s\n' kernel kernel/firmware kernel/firmware/acpi "$aml_path" > "$VERIFY_WORK/archive.list"
    for ssdt in "${SSDT_IMAGES[@]}"; do
        cpio --list --quiet < "$ssdt" > "$VERIFY_WORK/ssdt.list" ||
            release_die "Cannot read $ssdt as a cpio archive."
        cmp -s "$VERIFY_WORK/archive.list" "$VERIFY_WORK/ssdt.list" ||
            release_die "Unexpected SSDT archive contents in $ssdt."
        aml="$VERIFY_WORK/${ssdt##*/}.aml"
        cpio --extract --to-stdout --quiet "$aml_path" < "$ssdt" > "$aml"
        [[ -s $aml && $(head -c 4 "$aml") == SSDT ]] || release_die "$ssdt does not contain an SSDT table."
        od -An -v -tu1 "$aml" | awk '
            { for (i=1;i<=NF;i++) { if (n>=4 && n<8) len += $i * 256^(n-4); sum+=$i; n++ } }
            END { exit !(n>=36 && n==len && sum%256==0) }
        ' || release_die "Invalid ACPI table length or checksum: $ssdt"
        if [[ $PLATFORM == ptl ]]; then
            # Both images have the same OEM ID. Only EMB8 declares metadata properties.
            if [[ $ssdt == acpi/img_ssdt.img ]]; then
                LC_ALL=C grep -aFq 'orbbec,emb8-links' "$aml" &&
                    LC_ALL=C grep -azq 'orbbec,emb8$' "$aml" || release_die "$ssdt lacks EMB8 configuration."
            elif LC_ALL=C grep -aFq 'orbbec,emb8' "$aml"; then
                release_die "$ssdt must use first-row metadata."
            fi
            LC_ALL=C grep -aFq ORBC0001 "$aml" || release_die "$ssdt lacks the camera TGPIO ID."
        fi
    done
    if [[ $PLATFORM == ptl ]] && cmp -s -- "$VERIFY_WORK/img_ssdt.img.aml" "$VERIFY_WORK/img_ssdt_nomtd.img.aml"; then
        release_die 'EMB8 and first-row SSDTs contain the same table.'
    fi
    echo 'Package checksum, module identity/version/vermagic, source commits and SSDT archive checks passed.'
}

release_check_package() (
    set -euo pipefail
    PACKAGE=$(cd -- "$1" && pwd -P)
    release_validate_package
)

#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$SCRIPT_DIR/lib/common.sh"

# Replace cached downloads only after checking their SHA-256.
fetch() {
    local target=$1 digest=$2 url tmp
    shift 2
    if [[ -s $target ]] && printf '%s  %s\n' "$digest" "$target" | sha256sum -c --status; then return; fi
    tmp=$(mktemp "${target}.download.XXXXXXXX")
    for url in "$@"; do
        if curl --fail --location --retry 2 --connect-timeout 20 --max-time 900 \
            --proto '=https' --proto-redir '=https' --tlsv1.2 "$url" -o "$tmp" &&
            printf '%s  %s\n' "$digest" "$tmp" | sha256sum -c --status; then
            mv -f -- "$tmp" "$target"; return
        fi
        echo "Download/checksum failed: $url" >&2
    done
    rm -f -- "$tmp"
    release_die "cannot fetch verified archive: $target"
}

# Sourcing the file exposes fetch() without running the installer.
if [[ ${BASH_SOURCE[0]} != "$0" ]]; then return 0; fi
source "$SCRIPT_DIR/lib/versions.conf"
TOOLS=$(release_repo_root)
REPO=$TOOLS
if [[ -f $TOOLS/PTL_PATCH ]]; then REPO=$(pwd -P); fi
usage() {
    cat <<'HELP'
Usage: bash setup_build_env.sh [--platform ptl|arl] [--kernel RELEASE] [--check] [--jobs N]
Default: PTL and its platform DEFAULT_KERNEL (independent of this PC's uname/PCI ID).
--check  Read-only offline readiness report; exit 1 if requirements are missing.
Normal mode installs Ubuntu 24.04 amd64 build packages/target headers with sudo,
builds pinned IASL and media tools in .cache/build-env/prefix, initializes pinned
submodules and caches Linux sources. It does not install a kernel image, camera
modules, IPU firmware, SSDT or GRUB changes. No reboot is required on the build host.
Run as the checkout owner; sudo may prompt in your terminal for APT only.
HELP
}
PLATFORM_ARG=ptl
KERNEL=
CHECK=0
JOBS=$(nproc)
(( JOBS <= 8 )) || JOBS=8
while (($#)); do
    case "$1" in
        --platform|--kernel|--jobs)
            [[ $# -ge 2 && -n $2 ]] || release_die "$1 requires a value"
            case "$1" in --platform) PLATFORM_ARG=$2;; --kernel) KERNEL=$2;; --jobs) JOBS=$2;; esac
            shift 2;;
        --check) CHECK=1; shift;;
        -h|--help) usage; exit 0;;
        *) usage >&2; release_die "unknown argument: $1";;
    esac
done
[[ $PLATFORM_ARG == ptl || $PLATFORM_ARG == arl ]] || release_die 'select ptl or arl'
release_load_platform "$PLATFORM_ARG"
KERNEL=${KERNEL:-$DEFAULT_KERNEL}
[[ $KERNEL =~ $KERNEL_PATTERN ]] || release_die "unsupported $PLATFORM kernel: $KERNEL"
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || release_die '--jobs must be a positive integer'
source /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 && $(uname -m) == x86_64 ]] ||
    release_die 'bootstrap supports Ubuntu 24.04 x86_64; other hosts require manual preparation'
CACHE=$REPO/.cache/build-env
PREFIX=$CACHE/prefix
export PATH="$PREFIX/bin:$PATH"
PACKAGES=(build-essential gcc-13 g++-13 dkms git curl ca-certificates python3
    zstd xz-utils kmod cpio pciutils psmisc bc flex bison libelf-dev libssl-dev
    meson ninja-build pkg-config gettext perl m4 patch rsync file util-linux)
COMMANDS=(gcc g++ make git dkms curl tar xz zstd modinfo sha256sum cpio python3
    flex bison bc meson ninja pkg-config gettext patch rsync flock iasl media-ctl v4l2-ctl)
KERNEL_BASE=${KERNEL%%-*}
IFS=. read -r MAJOR MINOR PATCHLEVEL <<< "$KERNEL_BASE"
KERNEL_PREFIX=linux-$MAJOR.$MINOR
((10#$PATCHLEVEL == 0)) || KERNEL_PREFIX+=.$PATCHLEVEL
KERNEL_CACHE=$REPO/.cache/g300-driver/$KERNEL_PREFIX.tar.xz

report() {
    local failed=0 command config status version
    printf 'Build target: %s / %s (host: %s)\n' "$PLATFORM" "$KERNEL" "$(uname -r)"
    for command in "${COMMANDS[@]}"; do
        if ! command -v "$command" >/dev/null; then
            printf 'MISSING command: %s\n' "$command"; failed=1
        fi
    done
    for command in Makefile Module.symvers include/generated/autoconf.h; do
        if [[ ! -s /lib/modules/$KERNEL/build/$command ]]; then
            printf 'MISSING target headers: %s\n' "$command"; failed=1
        fi
    done
    if config=$(release_kernel_config "$KERNEL"); then
        echo "Target config: $config"
        if ! grep -Eq '^CONFIG_I2C_ATR=(m|y)$' "$config"; then
            echo 'MISSING CONFIG_I2C_ATR=m/y in target kernel'; failed=1
        fi
        if ! release_check_kernel_compiler "$config"; then failed=1; fi
    else
        echo 'MISSING target kernel configuration (/boot or headers .config)'; failed=1
    fi
    if ! iasl -v 2>/dev/null | grep -q "version $IASL_VERSION"; then
        echo "MISSING pinned IASL $IASL_VERSION"; failed=1
    fi
    for command in media-ctl v4l2-ctl; do
        version=$("$command" --version 2>/dev/null || true)
        if [[ $version != *" $V4L_VERSION"* ]]; then
            echo "MISSING pinned $command $V4L_VERSION"; failed=1
        fi
    done
    if status=$(git -C "$REPO" submodule status --recursive); then
        if grep -qE '^[-+U]' <<< "$status"; then
            echo 'MISSING submodules at parent-pinned commits'; failed=1
        fi
    else
        echo 'Cannot inspect submodules'; failed=1
    fi
    if [[ ! -s $KERNEL_CACHE ]] || ! xz -t "$KERNEL_CACHE" 2>/dev/null; then
        echo "MISSING Linux source cache: $KERNEL_CACHE"; failed=1
    elif [[ $KERNEL_PREFIX == linux-6.17 ]] &&
         ! printf '%s  %s\n' "$LINUX_6_17_SHA256" "$KERNEL_CACHE" | sha256sum -c --status; then
        echo 'INVALID Linux 6.17 source cache SHA256'; failed=1
    fi
    if [[ ! -f $TOOLS/PTL_PATCH ]] && { ! git -C "$REPO" diff --quiet || ! git -C "$REPO" diff --cached --quiet; }; then
        echo 'NOTE: release build requires committed tracked changes (environment setup can finish).'
    fi
    if (( failed )); then
        echo 'Environment incomplete. Run setup_build_env.sh without --check.'
        return 1
    fi
    echo 'Build and packaging prerequisites ready; hardware runtime is not checked.'
}
if (( CHECK )); then report; exit; fi
(( EUID != 0 )) || release_die 'run as the checkout owner without sudo; APT will request sudo itself'
release_need_commands sudo git
# Do not reset a developer's submodule checkout while preparing dependencies.
status=$(git -C "$REPO" submodule status --recursive)
if grep -qE '^[+U]' <<< "$status"; then
    release_die 'submodule HEAD/conflicts differ from gitlink; resolve them before setup'
fi
sudo -v
sudo apt-get update
sudo apt-get install -y --no-install-recommends "${PACKAGES[@]}" "linux-headers-$KERNEL"
config=$(release_kernel_config "$KERNEL") || release_die "headers do not supply $KERNEL configuration"
grep -Eq '^CONFIG_I2C_ATR=(m|y)$' "$config" || release_die 'target kernel lacks CONFIG_I2C_ATR=m/y'
release_check_kernel_compiler "$config" || release_die 'install the target kernel compiler shown above'
git -C "$REPO" submodule update --init --recursive
mkdir -p "$CACHE/downloads" "$PREFIX/bin" "$(dirname -- "$KERNEL_CACHE")"
exec 9>"$CACHE/setup.lock"
flock -n 9 || release_die 'another environment setup is running'
WORK=$(mktemp -d "$CACHE/work.XXXXXXXX")
trap 'rc=$?; if ((rc)); then echo "Setup failed; retained logs/build tree: $WORK" >&2; else rm -rf -- "$WORK"; fi' EXIT

fetch "$CACHE/downloads/$IASL_ARCHIVE" "$IASL_SHA256" "$IASL_URL"
fetch "$CACHE/downloads/$V4L_ARCHIVE" "$V4L_SHA256" "$V4L_URL" "$V4L_MIRROR"
if ! "$PREFIX/bin/iasl" -v 2>/dev/null | grep -q "version $IASL_VERSION"; then
    tar -xzf "$CACHE/downloads/$IASL_ARCHIVE" -C "$WORK"
    make -C "$WORK/acpica-unix-$IASL_VERSION" -j"$JOBS" iasl 2>&1 | tee "$WORK/iasl-build.log"
    install -m0755 "$WORK/acpica-unix-$IASL_VERSION/generate/unix/bin/iasl" "$PREFIX/bin/iasl"
fi
if [[ $("$PREFIX/bin/media-ctl" --version 2>/dev/null || true) != *" $V4L_VERSION"* ||
      $("$PREFIX/bin/v4l2-ctl" --version 2>/dev/null || true) != *" $V4L_VERSION"* ]]; then
    tar -xJf "$CACHE/downloads/$V4L_ARCHIVE" -C "$WORK"
    src=$WORK/v4l-utils-$V4L_VERSION
    meson setup "$src/build" "$src" --prefix="$PREFIX" --buildtype=release \
        -Dauto_features=disabled -Dv4l-utils=true -Dv4l2-ctl-libv4l=false -Dv4l2-ctl-stream-to=true \
        2>&1 | tee "$WORK/v4l-configure.log"
    ninja -C "$src/build" -j"$JOBS" utils/media-ctl/media-ctl utils/v4l2-ctl/v4l2-ctl \
        2>&1 | tee "$WORK/v4l-build.log"
    install -m0755 "$src/build/utils/media-ctl/media-ctl" "$src/build/utils/v4l2-ctl/v4l2-ctl" "$PREFIX/bin/"
fi
if [[ $KERNEL_PREFIX == linux-6.17 ]]; then
    kernel_hash=$LINUX_6_17_SHA256
else
    # Other ARL kernel versions use kernel.org's HTTPS checksum list.
    curl -fL --retry 2 --connect-timeout 20 --max-time 120 --proto '=https' --proto-redir '=https' \
        "https://cdn.kernel.org/pub/linux/kernel/v$MAJOR.x/sha256sums.asc" -o "$WORK/kernel-sha256sums.asc"
    kernel_hash=$(awk -v name="$KERNEL_PREFIX.tar.xz" '$2 == name {print $1}' "$WORK/kernel-sha256sums.asc")
    [[ $kernel_hash =~ ^[0-9a-f]{64}$ ]] || release_die 'cannot find exact Linux archive checksum'
fi
fetch "$KERNEL_CACHE" "$kernel_hash" "https://cdn.kernel.org/pub/linux/kernel/v$MAJOR.x/$KERNEL_PREFIX.tar.xz"
# Make the same tools available in a normal developer terminal.
printf 'export PATH=%q:"$PATH"\n' "$PREFIX/bin" > "$CACHE/env.sh"
report
# Compile only a temporary ASL copy: do not change /boot or source-tree artifacts.
cp -a "$REPO/acpi" "$WORK/acpi"
ias_flags=()
[[ $PLATFORM != ptl ]] || ias_flags=(-D PTL_FOUR_LINK_ROUTING)
(cd "$WORK/$(dirname -- "$ASL_SOURCE")"; iasl "${ias_flags[@]}" -li "$(basename -- "$ASL_SOURCE")") \
    2>&1 | tee "$WORK/asl-check.log"
[[ -s $WORK/${ASL_SOURCE%.asl}.aml ]] || release_die 'IASL produced no AML'
cp "$WORK/asl-check.log" "$CACHE/last-asl-check.log"
printf '\nReady. Run these commands:\n  cd %q\n  source %q\n' "$REPO" "$CACHE/env.sh"
if [[ -f $TOOLS/PTL_PATCH ]]; then
    printf '  sudo bash %q --platform %q --source-mode patch --kernel %q\n' "$TOOLS/build_all.sh" "$PLATFORM" "$KERNEL"
    printf '  bash %q --platform %q --source-mode patch --kernel %q\n' "$TOOLS/make_package_g300_driver.sh" "$PLATFORM" "$KERNEL"
else
    printf '  sudo bash build_all.sh --platform %q --kernel %q\n' "$PLATFORM" "$KERNEL"
    printf '  bash make_package_g300_driver.sh --platform %q --kernel %q\n' "$PLATFORM" "$KERNEL"
fi

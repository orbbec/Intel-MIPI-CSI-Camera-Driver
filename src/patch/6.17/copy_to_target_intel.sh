#!/usr/bin/env bash
# Shared ARL/PTL package installer. Never hot-unload or reboot.
set -Eeuo pipefail
usage() {
    echo "Usage: sudo $0 [--replace-dkms] [--check]"
    echo '  --replace-dkms  Back up and migrate known G300 DKMS registrations for this kernel.'
    echo '  --check         Check prerequisites only; do not write or remove anything.'
}
REPLACE_DKMS=0
CHECK_ONLY=0
while (($#)); do
    case $1 in
        --replace-dkms) REPLACE_DKMS=1;;
        --check) CHECK_ONLY=1;;
        -h|--help) usage; exit 0;;
        *) usage >&2; exit 2;;
    esac
    shift
done
[[ $EUID == 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
PACKAGE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
cd "$PACKAGE"
[[ -f PLATFORM && -f MODULES && -f lib/common.sh ]] || {
    echo 'Run copy_to_target_intel.sh inside a generated release package.' >&2; exit 1;
}
source lib/common.sh
release_load_platform "$(cat PLATFORM)"
SSDT_IMAGE=acpi/img_ssdt.img
if [[ ${0##*/} == copy_to_target_intel_nomtd.sh ]]; then
    [[ $PLATFORM == ptl ]] || release_die 'The first-row installer requires PTL.'
    SSDT_IMAGE=acpi/img_ssdt_nomtd.img
fi
release_need_commands sha256sum modinfo depmod update-initramfs update-grub mokutil cpio fuser tar
release_check_package "$PACKAGE"
KERNEL=$(tr -d '\r\n' < KERNEL_VERSION)
[[ $(uname -r) == "$KERNEL" && $(uname -m) == "$(cat ARCH)" ]] || release_die 'Kernel/architecture mismatch.'
[[ $(release_detect_platform) == "$PLATFORM" ]] || release_die 'Package/platform mismatch.'
secure_boot=$(mokutil --sb-state)
grep -q '^SecureBoot disabled' <<< "$secure_boot" || release_die 'This package requires Secure Boot disabled.'
grep -Eq '^CONFIG_I2C_ATR=(m|y)$' "/boot/config-$KERNEL" || release_die 'Kernel must provide CONFIG_I2C_ATR=m/y.'
[[ -f /boot/initrd.img-$KERNEL ]] || release_die "Missing initramfs for $KERNEL."
if [[ $PLATFORM == ptl ]]; then
    release_check_module_deps "$KERNEL" "$PACKAGE/modules"
fi
shopt -s nullglob
nodes=(/dev/video* /dev/v4l-subdev*)
if ((${#nodes[@]})) && fuser "${nodes[@]}" >/dev/null 2>&1; then
    release_die 'Camera nodes are in use. Stop capture/preview applications first.'
fi
if [[ -n $FIRMWARE_PATH ]]; then
    files=()
    for file in "/lib/firmware/$FIRMWARE_PATH"{,.zst,.xz}; do [[ ! -f $file ]] || files+=("$file"); done
    ((${#files[@]} == 1)) || release_die 'PTL firmware missing or ambiguous; follow README_CN.md.'
    case ${files[0]} in
        *.zst) hash=$(zstd -dq -c "${files[0]}" | sha256sum);;
        *.xz) hash=$(xz -dc "${files[0]}" | sha256sum);;
        *) hash=$(sha256sum "${files[0]}");;
    esac
    [[ ${hash%% *} == "$FIRMWARE_SHA256" ]] || release_die 'PTL firmware does not match this driver; see README_CN.md.'
fi
# Read module declarations without executing another package's dkms.conf.
migrate_names=()
migrate_versions=()
for conf in /var/lib/dkms/*/*/source/dkms.conf; do
    [[ -f $conf ]] || continue
    overlap=0
    while IFS= read -r module; do
        if grep -Eq "^[[:space:]]*BUILT_MODULE_NAME\[[^]]+\][[:space:]]*=[[:space:]]*[\"']?${module}[\"']?([[:space:]]|$)" "$conf"; then overlap=1; break; fi
    done < MODULES
    ((overlap)) || continue
    registration=$(dirname -- "$(dirname -- "$conf")")
    version=${registration##*/}
    name=$(basename -- "$(dirname -- "$registration")")
    case $name in
        ipu-camera-sensor|g300-camera-dphy-probe|g300-camera-build) ;;
        *) release_die "Unknown overlapping DKMS registration $name/$version; migrate it explicitly first.";;
    esac
    command -v dkms >/dev/null || release_die 'DKMS registration exists but dkms is unavailable.'
    status=$(dkms status -m "$name" -v "$version")
    while IFS= read -r line; do
        [[ $line == *,* ]] || continue
        registered_kernel=${line#*,}
        registered_kernel=${registered_kernel%%,*}
        registered_kernel=${registered_kernel//[[:space:]]/}
        [[ $registered_kernel == "$KERNEL" ]] || release_die "$name/$version also serves $registered_kernel; migrate all affected kernels explicitly."
    done <<< "$status"
    migrate_names+=("$name")
    migrate_versions+=("$version")
done
if ((${#migrate_names[@]})) && ((!REPLACE_DKMS)); then
    printf 'Existing G300 DKMS registration: %s\n' "${migrate_names[@]}" >&2
    release_die 'Re-run with --replace-dkms to back up and migrate it; no files changed.'
fi
if [[ $PLATFORM == ptl ]]; then
    printf 'Selected SSDT: %s\n' "$SSDT_IMAGE"
fi
if ((CHECK_ONLY)); then
    printf 'Preflight passed: %s, kernel %s, %s DKMS registration(s) to migrate. No files changed.\n' "$PLATFORM" "$KERNEL" "${#migrate_names[@]}"
    exit 0
fi
MODULE_DIR=/lib/modules/$KERNEL/updates/dkms
mkdir -p "/var/lib/g300-driver-intel/backup/$KERNEL"
BACKUP=$(mktemp -d "/var/lib/g300-driver-intel/backup/$KERNEL/${PLATFORM}-$(cat VERSION).XXXXXXXX")
mkdir -p "$BACKUP/root"
cp -- BUILD_INFO SOURCE_COMMITS VERSION KERNEL_VERSION PLATFORM "$BACKUP/"
command -v dkms >/dev/null && dkms status > "$BACKUP/dkms-status.txt" || true
: > "$BACKUP/paths-present.txt"
: > "$BACKUP/paths-absent.txt"
save_path() {
    local path=$1
    if [[ -e $path || -L $path ]]; then
        cp -a --parents -- "$path" "$BACKUP/root/"
        printf '%s\n' "$path" >> "$BACKUP/paths-present.txt"
    else printf '%s\n' "$path" >> "$BACKUP/paths-absent.txt"; fi
}
while IFS= read -r module; do
    for suffix in .ko .ko.zst .ko.xz .ko.gz; do save_path "$MODULE_DIR/$module$suffix"; done
    selected=$(modinfo -n "$module" 2>/dev/null || true)
    if [[ $selected == /* && -f $selected && $selected != "$MODULE_DIR/"* ]]; then save_path "$selected"; fi
done < MODULES
for path in /boot/img_ssdt.img /etc/default/grub.d/60-g300-camera.cfg "/boot/initrd.img-$KERNEL" /boot/grub/grub.cfg; do save_path "$path"; done
if ((${#migrate_names[@]})); then
    # DKMS may remove more modules than this package ships.
    save_path "/lib/modules/$KERNEL/updates"
    for i in "${!migrate_names[@]}"; do
        name=${migrate_names[$i]}
        version=${migrate_versions[$i]}
        save_path "/var/lib/dkms/$name/$version"
        source_path=$(realpath -e -- "/var/lib/dkms/$name/$version/source")
        save_path "$source_path"
        printf '%s/%s\n' "$name" "$version" >> "$BACKUP/migrated-dkms.txt"
    done
fi
cat > "$BACKUP/ROLLBACK.txt" <<EOF
Stop camera applications before restoring, as root:
  while IFS= read -r path; do rm -f -- "\$path"; done < '$BACKUP/paths-absent.txt'
  while IFS= read -r path; do
    if [ -d '$BACKUP/root'"\$path" ] && [ ! -L '$BACKUP/root'"\$path" ]; then
      mkdir -p -- "\$path"
      cp -a -- '$BACKUP/root'"\$path"/. "\$path"/
    else
      cp -a -- '$BACKUP/root'"\$path" "\$path"
    fi
  done < '$BACKUP/paths-present.txt'
  depmod -a '$KERNEL'
  update-initramfs -u -k '$KERNEL'
  update-grub
Then reboot and verify the restored versions. DKMS source/state is included when
--replace-dkms migrated a registration; inspect dkms status after restoring.
EOF
writing=0
trap 'rc=$?; if ((rc && writing)); then echo "Install failed; inspect backup before rebooting: $BACKUP" >&2; fi' EXIT
writing=1
for i in "${!migrate_names[@]}"; do dkms remove -m "${migrate_names[$i]}" -v "${migrate_versions[$i]}" --all; done
mkdir -p "$MODULE_DIR" /etc/default/grub.d
while IFS= read -r module; do
    rm -f -- "$MODULE_DIR/$module.ko" "$MODULE_DIR/$module.ko.zst" "$MODULE_DIR/$module.ko.xz" "$MODULE_DIR/$module.ko.gz"
    install -m 0644 -- "modules/$module.ko.zst" "$MODULE_DIR/$module.ko.zst"
done < MODULES
install -m 0644 -- "$SSDT_IMAGE" /boot/img_ssdt.img
cat > /etc/default/grub.d/60-g300-camera.cfg <<'EOF'
case " ${GRUB_EARLY_INITRD_LINUX_CUSTOM:-} " in
    *" img_ssdt.img "*) ;;
    *) GRUB_EARLY_INITRD_LINUX_CUSTOM="${GRUB_EARLY_INITRD_LINUX_CUSTOM:+${GRUB_EARLY_INITRD_LINUX_CUSTOM} }img_ssdt.img";;
esac
EOF
depmod -a "$KERNEL"
while IFS= read -r module; do
    [[ $(readlink -f -- "$(modinfo -n "$module")") == "$(readlink -f -- "$MODULE_DIR/$module.ko.zst")" ]] || release_die "A different $module has load precedence; inspect depmod before reboot."
done < MODULES
update-initramfs -u -k "$KERNEL"
update-grub
grep -q img_ssdt.img /boot/grub/grub.cfg
echo "Driver and ACPI installed. Backup: $BACKUP"
if [[ $PLATFORM == ptl ]]; then
    echo 'Reboot, then check streaming with OrbbecViewer or the Orbbec SDK.'
else
    echo 'Reboot, then run: sudo bash verify.sh'
fi
if [[ $PLATFORM == arl ]]; then
    echo 'For preview, run: sudo bash setup_media.sh && bash preview.sh'
fi

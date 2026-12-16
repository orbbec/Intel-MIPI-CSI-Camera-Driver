#!/usr/bin/env bash
# Re-enumerate the camera stack after changing a GMSL connection.
set -euo pipefail
shopt -s nullglob

fail() { echo "$*" >&2; exit 1; }
(( EUID == 0 && $# == 0 )) || fail "Usage: sudo bash $0"
cd -- "$(dirname -- "$0")"
for cmd in flock fuser rmmod modprobe modinfo udevadm media-ctl; do
    command -v "$cmd" >/dev/null || fail "Missing command: $cmd"
done
exec 9>/run/lock/orbbec-gmsl-reconnect.lock
flock -n 9 || fail "Another reconnect is running."

bus=/sys/bus/i2c
controllers=("$bus"/devices/i2c-INTC1139:*)
des=max96724
if (( ! ${#controllers[@]} )); then
    controllers=("$bus"/devices/i2c-INTC1137:*)
    des=max9296a
fi
(( ${#controllers[@]} )) || fail "No supported ACPI deserializer found."
for module in max_serdes max96717 g3xx "$des"; do
    modinfo "$module" >/dev/null || fail "Missing installed module: $module"
    if [[ -f MODULE_INFO.tsv ]]; then
        file="modules/${module//_/-}.ko.zst"
        expected=$(modinfo -F srcversion "$file")
        [[ $expected && $(modinfo -F srcversion "$module") == "$expected" ]] ||
            fail "Installed $module differs from the driver package."
        if [[ -d /sys/module/$module ]]; then
            [[ $(cat "/sys/module/$module/srcversion") == "$expected" ]] ||
                fail "Loaded $module differs from the driver package. Finish driver installation first."
        fi
    fi
done
[[ $(modinfo -F version g3xx) == "$(cat VERSION)" ]] || fail "Package and installed g3xx versions differ."

nodes=(/dev/media* /dev/video* /dev/v4l-subdev* /dev/camsync*)
if (( ${#nodes[@]} )) && fuser -s "${nodes[@]}"; then
    fuser -v "${nodes[@]}" >&2 || true
    fail "Close Viewer, capture programs, the trigger source and other media clients before reconnecting."
fi

# A module reload detaches every device using it. Check ownership before
# touching either controller, including devices bound under plain I2C names.
roots=()
for ctrl in "${controllers[@]}"; do roots+=("$(realpath "$ctrl")"); done
for driver in g3xx max96717 "$des"; do
    for link in "$bus/drivers/$driver"/*; do
        [[ -L $link && ${link##*/} != module ]] || continue
        devpath=$(realpath "$link")
        ours=false
        for root in "${roots[@]}"; do
            if [[ $devpath == "$root" || $devpath == "$root/"* ]]; then ours=true; break; fi
        done
        [[ $ours == true ]] || fail "$driver is also bound outside the target stack: $devpath"
    done
done
for holder in /sys/module/max_serdes/holders/*; do
    case ${holder##*/} in max96717|g3xx|"$des") ;; *) fail "max_serdes is also used by ${holder##*/}";; esac
done

# Discard any cached development-tool mapping before video nodes change.
if [[ $des == max96724 ]]; then
    rm -f -- /tmp/g300-ptl-nodes.env
fi

# V4L2 holds module references on registered subdevices. Release leaves
# before the deserializer destroys their I2C adapters. Keep IPU and V4L2 loaded.
for driver in g3xx max96717 "$des"; do
    for device in "$bus/drivers/$driver"/i2c-*; do
        echo "Detach $driver ${device##*/}"
        echo "${device##*/}" > "$bus/drivers/$driver/unbind"
    done
done
for module in g3xx max96717 "$des" max_serdes; do
    if [[ -d /sys/module/$module ]]; then rmmod "$module"; fi
done
# Load downstream drivers first so each remote probes on its isolated link.
for module in max_serdes g3xx max96717 "$des"; do modprobe "$module"; done
udevadm settle --timeout=30

# Verify the entities on the same media controller as each deserializer.
# Adapter and subdevice numbers can change across a reload.
media_devices=(/dev/media*)
declare -A controller_media=()
count=0
for ctrl in "${controllers[@]}"; do
    [[ -L $ctrl/driver && $(basename "$(readlink "$ctrl/driver")") == "$des" ]] ||
        fail "Deserializer failed to bind: ${ctrl##*/}"
    names=("$ctrl"/video4linux/*/name)
    (( ${#names[@]} == 1 )) || fail "Missing deserializer media node: ${ctrl##*/}"
    des_entity=$(cat "${names[0]}")
    media=
    for candidate in "${media_devices[@]}"; do
        if media-ctl -d "$candidate" -e "$des_entity" >/dev/null 2>&1; then
            media=$candidate
            break
        fi
    done
    [[ $media ]] || fail "Deserializer missing from media graph: $des_entity"
    controller_media["$media"]=1
    for ser in "$ctrl"/i2c-*/i2c-INTC1140:* "$ctrl"/i2c-*/i2c-INTC1138:*; do
        [[ -L $ser/driver ]] || continue
        cams=("$ser"/i2c-*/i2c-INTC10CE:*)
        (( ${#cams[@]} == 1 )) && [[ -L ${cams[0]}/driver ]] ||
            fail "Serializer bound without its camera: ${ser##*/}"
        names=("${cams[0]}"/video4linux/*/name)
        (( ${#names[@]} == 5 )) || fail "Incomplete camera media graph: ${cams[0]##*/}"
        for name in "${names[@]}"; do
            media-ctl -d "$media" -e "$(cat "$name")" >/dev/null ||
                fail "Camera entity missing from $media: $(cat "$name")"
        done
        echo "Camera ready: $(cat "${cams[0]}/firmware_node/path") on $media"
        ((count+=1))
    done
done
if (( !count )); then
    [[ $des == max96724 ]] || fail "No camera reconnected."
    for media in "${!controller_media[@]}"; do
        graph=$(media-ctl -d "$media" -p) || fail "Cannot inspect $media."
        [[ $graph == *"Intel IPU7 CSI2 "* && $graph != *"Intel IPU7 ISYS Capture "* ]] ||
            fail "No camera reconnected, but the capture topology is not empty on $media."
    done
    echo "No cameras enumerated. No IPU7 capture nodes registered."
    exit 0
fi
echo "Reconnected $count camera(s)."

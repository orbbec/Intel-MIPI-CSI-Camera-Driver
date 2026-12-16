# Build the Intel PTL camera driver

[简体中文](README_CN.md) · [Install a prebuilt package](../../../bin/6.17/README.md)

Use Ubuntu 24.04 x86-64 with Bash and sudo. Initial setup requires internet access. The build host may run a different kernel. The [PTL profile](lib/platforms/ptl.conf) selects the target kernel. You need its headers with `CONFIG_I2C_ATR=m` or `y`.

## Script overview

| Working directory | Script | Purpose |
| --- | --- | --- |
| Intel checkout | `setup_build_env.sh` | Prepare the build environment or check dependencies with `--check` |
| Intel checkout | `build_all.sh` | Compile the driver modules |
| Intel checkout | `make_package_g300_driver.sh` | Create runtime and developer archives with checksums |
| Extracted runtime | `copy_to_target_intel.sh` | Install with separate EMB8 nodes |
| Extracted runtime | `copy_to_target_intel_nomtd.sh` | Install with metadata in the first image row |
| Extracted runtime | `reconnect.sh` | Re-enumerate cameras after changing connections |

Keep the complete build directory, including `lib/`. Use the scripts in the extracted runtime package to install the driver and reconnect cameras.

## 1. Prepare the Intel checkout

Start at the root of the Orbbec `PTL` checkout. Use one Bash session and stop on any error. The first run clones the official Intel sources into a dedicated sibling directory named `intel-ptl`. Later runs reuse that checkout and its cache. To rebuild the same staged patch in the same terminal, go to step 2. Before updating the Orbbec checkout, reverse the old patch as shown in step 3. Run the APT commands only on first use.

```bash
sudo apt-get update
sudo apt-get install -y git ca-certificates
```

```bash
PTL_DIR="$PWD/src/patch/6.17"
(cd "$PTL_DIR" && sha256sum -c SHA256SUMS)
PATCH_FILE="$PTL_DIR/$(cat "$PTL_DIR/PTL_PATCH")"
cd ..
if [[ ! -e intel-ptl ]]; then
  git clone https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver.git intel-ptl
fi
cd intel-ptl
test -d .git && git diff --quiet && git diff --cached --quiet || { echo "Check the Intel checkout and remove any previous patch first." >&2; false; }
base=$(cat "$PTL_DIR/lib/ptl-base")
git cat-file -e "$base^{commit}" 2>/dev/null || git fetch origin "$base"
git checkout --detach "$base"
git submodule update --init --recursive --depth 1 --jobs 2
git apply --check --index --whitespace=nowarn "$PATCH_FILE"
git apply --index --whitespace=nowarn "$PATCH_FILE"
git diff --cached --shortstat
```

[PTL_PATCH](PTL_PATCH) selects the integration patch for [VERSION](VERSION). Keep HEAD at the [Intel baseline](lib/ptl-base) and the changes staged. The parent commit pins both submodules. DKMS applies the IPU7 patches in a temporary build directory.

## 2. Set up and build

Stay in the Intel checkout. Run setup as its owner. If the dependency check fails, setup installs packages and headers through APT, builds the pinned IASL and media tools, and verifies the Linux source archive.

```bash
source "$PTL_DIR/lib/platforms/ptl.conf"
kernel=$DEFAULT_KERNEL
if ! bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel" --check; then
  bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel"
  bash "$PTL_DIR/setup_build_env.sh" --platform ptl --kernel "$kernel" --check
fi
```

After the check passes, run the following commands once. They build in an isolated DKMS directory without installing the driver on the build host.

```bash
sudo bash "$PTL_DIR/build_all.sh" --platform ptl --source-mode patch --kernel "$kernel"
bash "$PTL_DIR/make_package_g300_driver.sh" --platform ptl --source-mode patch --kernel "$kernel"
```

## 3. Verify the output

```bash
(
  set -e
  cd dist/ptl
  name="g300-driver-intel-ptl-v$(cat "$PTL_DIR/VERSION")-k$kernel"
  sha256sum -c "$name.tar.gz.sha256" "$name-source.tar.gz.sha256"
)
```

Packaging checks the modules, source records and SSDTs automatically. Confirm that both archive checksums pass. Use the paths printed by the packaging script. Send only the runtime `.tar.gz` and its `.sha256` file to the [target system](../../../bin/6.17/README.md). Keep `-source.tar.gz` and its checksum on the build host.

`BUILD_INFO` records the source fingerprint and `SOURCE_COMMITS` lists the Intel revisions. To build local edits, stage the files with `git add` and repeat the build and packaging steps.

The fingerprint identifies the source and distinguishes build directories. Runtime filenames end with the full kernel release, for example `-k6.17.0-42-generic.tar.gz`. Packaging refuses to overwrite existing outputs. To repackage, append `--output ../new-dist` to the packaging command and replace `cd dist/ptl` with `cd ../new-dist` in the checksum step.

To undo the patch in an otherwise unchanged Intel checkout, run the following command from that checkout.

```bash
git apply --reverse --index --whitespace=nowarn "$PATCH_FILE"
```

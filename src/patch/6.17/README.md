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

Start at the root of the Orbbec `PTL` checkout. Use one Bash session and stop on any error. Run the APT commands only on first use.

```bash
sudo apt-get update
sudo apt-get install -y git ca-certificates
```

The following block clones the Intel sources into `src/patch/6.17/intel-ptl/` on first use and returns to the Orbbec repository root. The Orbbec repository ignores this directory, including the download cache (`.cache/`), build output (`out/`) and packages (`dist/ptl/`). If the same patch is already staged, skip to step 2.

```bash
(
  set -e
  cd src/patch/6.17
  sha256sum -c SHA256SUMS
  if [[ ! -e intel-ptl ]]; then
    git clone https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver.git intel-ptl
  fi
  cd intel-ptl
  if [[ ! -d .git ]] || ! git diff --quiet || ! git diff --cached --quiet; then
    echo "Check the Intel checkout and any existing changes before applying the patch." >&2
    exit 1
  fi
  base=$(cat ../lib/ptl-base)
  git cat-file -e "$base^{commit}" 2>/dev/null || git fetch origin "$base"
  git checkout --detach "$base"
  git submodule update --init --recursive --depth 1 --jobs 2
  patch="../$(cat ../PTL_PATCH)"
  git apply --check --index --whitespace=nowarn "$patch"
  git apply --index --whitespace=nowarn "$patch"
  git diff --cached --shortstat
)
```

[PTL_PATCH](PTL_PATCH) selects the integration patch for [VERSION](VERSION). Keep HEAD at the [Intel baseline](lib/ptl-base) and the changes staged. The parent commit pins both submodules. DKMS applies the IPU7 patches in a temporary build directory.

## 2. Set up and build

From the Orbbec repository root, enter the Intel checkout. Run setup as its owner. If the dependency check fails, setup installs packages and headers through APT, builds the pinned IASL and media tools, and verifies the Linux source archive.

```bash
cd src/patch/6.17/intel-ptl
source ../lib/platforms/ptl.conf
kernel=$DEFAULT_KERNEL
if ! bash ../setup_build_env.sh --platform ptl --kernel "$kernel" --check; then
  bash ../setup_build_env.sh --platform ptl --kernel "$kernel"
  bash ../setup_build_env.sh --platform ptl --kernel "$kernel" --check
fi
```

After the check passes, run the following commands once. They build in an isolated DKMS directory without installing the driver on the build host.

```bash
sudo bash ../build_all.sh --platform ptl --kernel "$kernel"
bash ../make_package_g300_driver.sh --platform ptl --kernel "$kernel"
```

## 3. Verify the output

```bash
(
  set -e
  name="g300-driver-intel-ptl-v$(cat ../VERSION)-k$kernel"
  cd dist/ptl
  sha256sum -c "$name.tar.gz.sha256" "$name-source.tar.gz.sha256"
)
```

Packaging checks the modules, source records and SSDTs automatically. Confirm that both archive checksums pass. Use the paths printed by the packaging script. Send only the runtime `.tar.gz` and its `.sha256` file to the [target system](../../../bin/6.17/README.md). Keep `-source.tar.gz` and its checksum on the build host.

`BUILD_INFO` records the source fingerprint and `SOURCE_COMMITS` lists the Intel revisions. The Intel checkout has its own Git index. To build local edits, run `git add -- <source-file>` inside `intel-ptl/` for each changed source file, then repeat the build and packaging steps. Keep `.cache/`, `out/` and `dist/` out of the index.

The fingerprint identifies the source and distinguishes build directories. Runtime filenames end with the full kernel release, for example `-k6.17.0-42-generic.tar.gz`. Packaging refuses to overwrite existing outputs. To repackage, append `--output dist/ptl-new` to the packaging command and replace `cd dist/ptl` with `cd dist/ptl-new` in the checksum step.

Before updating the Orbbec checkout, reverse the old patch from `intel-ptl/` if you have made no other source changes. This keeps the cache and build outputs.

```bash
git apply --reverse --index --whitespace=nowarn "../$(cat ../PTL_PATCH)"
```

# Orbbec G3xx Intel GMSL Driver 1.0.09

English | [简体中文](README_CN.md)

## Supported platforms

| Intel platform | IPU | Git branch |
|---|---|---|
| Arrow Lake (ARL) | IPU6 | [master](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/tree/master) (default) |
| Panther Lake (PTL) | IPU7 | [PTL](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/tree/PTL) |

This guide covers Intel ARL systems with the MAX9296A deserializer running Ubuntu 24.04 x86_64 with kernel `6.17.0-14-generic`. For PTL systems, follow the [PTL installation guide](https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver/blob/PTL/README.md).

## Clone the repository

```bash
cd ~
git clone -b master https://github.com/orbbec/Intel-MIPI-CSI-Camera-Driver.git Orbbec_G3xx_Intel_GMSL_ARL
cd Orbbec_G3xx_Intel_GMSL_ARL
```

## Install the MAX9296A prebuilt package

Run these commands from the repository root on Ubuntu 24.04 x86_64 for target kernel `6.17.0-14-generic`, then reboot and verify as described below.

```bash
bash 01-tools.sh &&
bash 04-install.sh --archive bin/MAX9296A/6.17.0-14-generic/v1.0.09/g300-driver-intel-v1.0.09-k6.17.0-14-generic.tar.gz
```

## Build from source patches

```bash
bash 01-tools.sh &&
bash 02-patch.sh &&
bash 03-build.sh &&
bash 04-install.sh
```

1. **Tools** — `01-tools.sh` installs the target kernel, headers and required tools. It verifies bundled tool sources in `downloads/` before use. It downloads a replacement if an archive is missing or fails verification.
2. **Patches** — `02-patch.sh` shallow-fetches pinned revisions of Intel’s main repository and the IPU6 and IPU7 submodules, then applies the two cumulative patches. The first online run requires GitHub access. The full archive also includes three Git pack files for `bash 02-patch.sh --offline`.
3. **Build** — `03-build.sh` downloads Linux 6.17.9 source or reuses a verified `downloads/linux-6.17.9.tar.xz`. It builds and verifies 14 kernel modules, compiles the board SSDT and creates the installation package. Each build has its own working directory and DKMS record.
4. **Install** — `04-install.sh` checks the latest successful build in `package/`, verifies the board AML and the bundled IPU6 20250213 firmware, and installs the modules, SSDT and TGPIO tools. It backs up differing firmware before installing `lib/firmware/ipu6epmtl_fw.bin` at `/lib/firmware/intel/ipu/ipu6epmtl_fw.bin`, then updates the boot configuration.

## Reboot and verify

Run `sudo reboot` after installation. Confirm that `uname -r` reports `6.17.0-14-generic`, then verify the driver and list the camera devices.

```bash
uname -r
cd ~/Orbbec_G3xx_Intel_GMSL_ARL/package
bash verify.sh
v4l2-ctl --list-devices
```

Use the matching SDK or Viewer to confirm device discovery and streaming on the camera.

## Maintenance scripts in the package

Open `package/` for `reconnect.sh` (reconnect cameras), `switch_metadata.sh` (select the metadata mode) and `verify.sh` (verify the installation). The media discovery helper is the hidden file `.g300_media_discovery.sh`. Trigger tools, the service and the udev rule are under `tgpio/`. In a source build, step 02 prepares their sources and step 03 includes them in the driver archive.

## Build directly from source

After steps 01 and 02, run the following from the repository root.

```bash
cd source
bash build_all.sh --kernel 6.17.0-14-generic
bash make_package_g300_driver.sh --kernel 6.17.0-14-generic
```

Relative to `source/`, the default build output is `out/1.0.09/6.17.0-14-generic/` and packages are under `dist/v1.0.9/`. If build output already exists, set `G300_BUILD_DIR` to the same new directory for both commands.

## Files and troubleshooting

Patches are in `src/patch/ARL/v1.0.09/`, cached downloads in `downloads/`, patched source in `source/` and build directories in `work/`. The `package/` link points to the latest successful package. If a step fails, check the last error in its log under `logs/` and rerun that step.

Before packaging manually, confirm that `iasl -v` reports `20260408`. Steps 03 and 04 check the AML for the package’s `G300_DES` selection. If you change the board sources, recheck the wiring and reference AML. TGPIO requires BIOS support and physical sync wiring. With Secure Boot enabled, the local DKMS signing key must be trusted to load the modules.

## Source revisions

| Intel upstream repository | Pinned commit |
|---|---|
| [Intel-MIPI-CSI-Camera-Reference-Driver](https://github.com/intel/Intel-MIPI-CSI-Camera-Reference-Driver) | `8c83b94a7649f45cfe976c6d42d89662a060019a` |
| [ipu6-drivers](https://github.com/intel/ipu6-drivers) | `504893c3bd71240742be6430a6a46e1f5176a01f` |
| [ipu7-drivers](https://github.com/intel/ipu7-drivers) | `44bbc2de71fe5e7a5a7124d4c5e5900e70e13736` |

## Previous driver packages

Prebuilt releases v1.0.01 through v1.0.08 are grouped by version. Select the archive matching your kernel. From the repository’s `bin/` directory, run `sha256sum -c SHA256SUMS` to verify the archives. [Previous driver packages](bin/MAX9296A/)

[Validation results](doc/validation/v1.0.09/RESULTS_CN.md)

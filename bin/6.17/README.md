# Install the Intel PTL camera driver

[简体中文](README_CN.md) · [Hardware](../../README.md) · [Build from source](../../src/patch/6.17/README.md)

## 1. Check the target

- Use Ubuntu 24.04 x86-64 on Intel PTL with IPU7, GRUB and an initramfs. The full `uname -r` release must match the runtime archive. The kernel needs `CONFIG_I2C_ATR=m` or `y`.
- Disable Secure Boot. Enable the IPU and camera I²C controllers in the BIOS.
- If the matching IPU7 firmware is missing, download [`ipu7ptl_fw.bin`](https://raw.githubusercontent.com/intel/ipu7-camera-bins/364b1d180dbe5f47545649ca7782d0e91e38eedf/lib/firmware/intel/ipu/ipu7ptl_fw.bin) from Intel and place it at `/lib/firmware/intel/ipu/ipu7ptl_fw.bin`. Keep only one copy, either uncompressed or with the `.xz` or `.zst` suffix. The installer checks the uncompressed SHA-256 against the [PTL profile](../../src/patch/6.17/lib/platforms/ptl.conf).

## 2. Verify and extract

Download one runtime `.tar.gz` and its matching `.tar.gz.sha256` from [this directory](./). Different builds can have the same filename. Download the archive and checksum together, place them in an empty directory and verify the SHA-256 before extraction. Start Bash there as a user with sudo access. Stop on any failure.

```bash
sudo apt-get update
sudo apt-get install -y tar gzip kmod zstd xz-utils cpio pciutils mokutil psmisc v4l-utils
```

```bash
archives=(g300-driver-intel-ptl-v*-k"$(uname -r)".tar.gz)
if [[ ${#archives[@]} == 1 && -f ${archives[0]} ]]; then
  pkg=${archives[0]%.tar.gz}
  sha256sum -c "$pkg.tar.gz.sha256" &&
    tar -xzf "$pkg.tar.gz" &&
    cd "$pkg"
else
  echo "Expected one PTL runtime archive for $(uname -r)" >&2
  false
fi
```

Stay in the extracted directory. Both preflight and installation check the files, modules, source records and SSDTs automatically.

## 3. Select metadata mode and install

Close OrbbecViewer and all capture programs. Follow only one option below. Run the preflight check first. Confirm the selected SSDT and wait for `Preflight passed` before running the installation command.

### Option A — Separate EMB8 nodes

Preflight check

```bash
sudo bash copy_to_target_intel.sh --check
```

Install

```bash
sudo bash copy_to_target_intel.sh
```

### Option B — Metadata in the first image row

Preflight check

```bash
sudo bash copy_to_target_intel_nomtd.sh --check
```

Install

```bash
sudo bash copy_to_target_intel_nomtd.sh
```

### If the preflight check fails

- If you see `Missing kernel dependencies` on an Ubuntu generic kernel, run `sudo apt-get install "linux-modules-extra-$(uname -r)"` and repeat the preflight check for your chosen mode.
- If the installer finds an existing G300 DKMS registration, review its version and kernel. To migrate it, append `--replace-dkms` to both the preflight and installation commands. The installer stops if the registration also serves other kernels.

### After installation

Save the backup path printed by the installer and reboot after installation succeeds.

## 4. Check streaming after reboot

Connect the cameras. Obtain a PTL-compatible version of OrbbecViewer or the Orbbec SDK separately. Select the camera by serial number, start the required streams and confirm that images continue to update. In EMB8 mode, start the matching metadata stream for each image stream.

## 5. Reconnect after changing cameras

Reconnection uses `media-ctl` from the Ubuntu 24.04 `v4l-utils` package installed in step 2. Close all capture programs and stop the trigger source. After changing connections, run the following command from the extracted runtime directory.

```bash
sudo bash reconnect.sh
```

The script re-enumerates all cameras on the affected controllers. Device numbers may change. Check the camera count, reopen the Viewer or SDK application, select the camera again and verify streaming.

## Roll back

Close capture programs and follow `ROLLBACK.txt` in the backup directory printed by the installer under `/var/lib/g300-driver-intel/backup/<kernel-release>/`. Reboot and check the restored driver.

# Orbbec GMSL camera driver for Intel PTL

[简体中文](README_CN.md)

This branch supports Orbbec cameras on Intel Panther Lake (PTL) platforms with IPU7.

Currently supported camera models include Gemini 335Lg and Gemini 305G.

| Linux kernel series | Install a prebuilt driver | Build from source |
| --- | --- | --- |
| 6.17 | [Download the runtime package](bin/6.17/) · [Install and verify](bin/6.17/README.md) | [Integration patch and tools](src/patch/6.17/) · [Build and package](src/patch/6.17/README.md) |

Runtime packages are named `g300-driver-intel-ptl-v<version>-k<full-kernel-release>.tar.gz`. For a prebuilt installation, download the runtime `.tar.gz` and its matching `.tar.gz.sha256` file. Run `uname -r` and confirm that the full kernel release matches the package.

The installer checks the package during preflight and installation. After rebooting, use a PTL-compatible version of OrbbecViewer or the Orbbec SDK to check streaming.

## Directory layout

Both directories are organized by kernel series.

- [`bin/`](bin/) contains prebuilt driver packages, SHA-256 checksums and installation instructions.
- [`src/patch/`](src/patch/) contains integration patches, supporting scripts and build instructions.

## Platform requirements

- **System** — Ubuntu 24.04 x86-64 with GRUB and an initramfs. See the [installation guide](bin/6.17/README.md) for the IPU7 firmware download.
- **Connections** — The PTL-UH reference board uses MAX96724 deserializers and supports LinkA/B/C/D.
- **Metadata** — Choose separate EMB8 nodes or metadata in the first image row during installation.

Each release provides one integration patch against a [pinned Intel commit](src/patch/6.17/lib/ptl-base). [VERSION](src/patch/6.17/VERSION) identifies the driver release.

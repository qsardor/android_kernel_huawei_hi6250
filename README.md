# android_kernel_huawei_hi6250

Linux 4.9 kernel for Huawei Kirin 659 patched for KernelSU-Next (Legacy).

<img src="https://img.shields.io/badge/Build-Passing-brightgreen?style=for-the-badge" height="20"/> <img src="https://img.shields.io/badge/Branch-Legacy_v3.2.0-red?style=for-the-badge" height="20"/> <img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" height="20"/>

## The Why
Standard KernelSU dropped support for legacy non-GKI kernels, and the new KernelSU-Next v3.4.0 breaks compatibility. This project completely patches a Linux 4.9 Kirin 659 kernel to force manual VFS hooks, evade C90 compiler errors, and package a stable `v3.2.0-legacy` root environment that bypasses Huawei's split-partition traps.

## Quick Start

```bash
./setup.sh
bash build.sh
fastboot flash kernel out_images/Phenix_KSU-permissive-[DATE].img
```

> [!WARNING]
> **The Manager Trap:** You MUST use the `v3.2.0` or `v3.3.0` Manager APK included in the `Release.zip`. Do not update to v3.4.0 or you will lose root.

## Features & Architecture

* **Smart AST Injection:** `inject_hooks.py` dynamically parses and injects KernelSU hooks strictly *after* C90 variable declarations to prevent `mixed declarations` errors.
* **Kprobes Evasion:** `setup.sh` forcefully sets `CONFIG_KSU_MANUAL_HOOK=y` to prevent dynamic linking failures on Huawei architectures.
* **Unified Packaging:** Automatically pulls the matching `v3.2.0` Manager APK from GitHub and zips it alongside the kernel images.

## Huawei Flashing Requirements

Huawei EMUI 8/9 explicitly splits the kernel and ramdisk. Standard `fastboot flash boot` will cause a fatal partition length error.
* Unlock bootloader via **PotatoNV** (hardware test-point method).
* Flash strictly to the `kernel` partition using the provided `flash.bat`.

## Credits & License
MIT License.

**Architected and engineered by Q.S@RDOR & Antigravity.**

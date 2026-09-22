# Kirin 659 Linux 4.9 KernelSU-Next Integration

This repository contains the Linux 4.9 kernel source for Huawei Kirin 659 devices (like the P20 Lite), specifically patched to support **KernelSU-Next (Legacy Branch)**.

## Why KernelSU-Next Legacy?
Standard KernelSU dropped support for legacy non-GKI kernels (Linux 4.x). KernelSU-Next maintains a `legacy` branch designed exactly for these older devices.

### Important: Manager APK Version
Because the KernelSU-Next `legacy` branch was permanently branched off before v3.4.0, **you MUST use the v3.2.0 or v3.3.0 Manager APK.** 
If you update the Manager to v3.4.0+, you will receive a red **"Kernel Update Required"** error and root will be disabled.

Download the compatible manager here:
[KernelSU_Next_v3.2.0_33129-release.apk](https://github.com/KernelSU-Next/KernelSU-Next/releases/download/v3.2.0/KernelSU_Next_v3.2.0_33129-release.apk)

## Changes made to support Linux 4.9:
1. **Manual VFS Hooks:** `KPROBES` dynamic hooking fails on this kernel. The kernel `phenix_defconfig` sets `CONFIG_KSU_MANUAL_HOOK=y` to force static C hooks, which are hardcoded into `fs/exec.c`, `fs/open.c`, `fs/read_write.c`, and `fs/stat.c`.
2. **Reboot Hook:** `ksu_handle_sys_reboot` was manually injected into `kernel/reboot.c` to support the KSU Safe Mode toggle from the manager app.
3. **Header Patches:** Added sed replacements in `setup.sh` to change `<linux/compiler_types.h>` to `<linux/compiler.h>` and `<linux/sched/signal.h>` to `<linux/sched.h>` for Linux 4.9 compatibility.
4. **Huawei Boot Fail Monitor:** Ensured `CONFIG_HUAWEI_BFM=y` is set so Huawei's proprietary `hwbfm` driver compiles correctly and doesn't cause linker errors.

## Building
You can use the GitHub Action to build, or build locally on WSL2/Linux:
```bash
./setup.sh
bash build.sh
```
Flash the resulting image via Fastboot (remember that EMUI 8/9 uses the `kernel` partition):
```bash
fastboot flash kernel out_images/Phenix_KSU-permissive-[DATE].img
```

## Installation & Flashing Instructions

### 1. Bootloader Unlock (Prerequisite)
Since Huawei stopped providing official bootloader unlock codes, you must unlock the bootloader using a hardware test-point method:
- Use **PotatoNV** (open-source tool for Kirin chipsets).
- Requires opening the device back cover and shorting the test point to enter USB COM 1.0 download mode.

### 2. Flashing the Kernel
Unlike standard Android devices that use the \oot\ partition, **Huawei EMUI 8/9 devices split the kernel and ramdisk**. Our \uild.sh\ packs them into an Android boot image format, but it **MUST be flashed to the \kernel\ partition**.

1. Reboot your device to the bootloader (Fastboot mode):
   \\ash
   adb reboot bootloader
   \2. Flash the generated image to the kernel partition:
   \\ash
   fastboot flash kernel out_images/Phenix_KSU-permissive-*.img
   \3. Reboot the device:
   \\ash
   fastboot reboot
   \
> **Note:** Flashing to \oot\ or \amdisk\ incorrectly will result in a bootloop or a \partition length get error\.

## Bug Fixes Applied
- **C90 Mixed Declarations:** Fixed \ISO C90 forbids mixed declarations and code\ warnings in \s/stat.c\, \s/open.c\, \s/exec.c\, and \kernel/reboot.c\.
- **Kconfig BOM Warning:** Converted \drivers/huawei_platform/net/himos/Kconfig\ to UNIX line endings to fix unsupported character warnings.
- **ZSMALLOC Override:** Removed duplicate \CONFIG_ZSMALLOC\ entries in \phenix_defconfig\.

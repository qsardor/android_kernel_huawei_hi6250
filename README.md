# android_kernel_huawei_hi6250

Production-grade Linux 4.9.337 kernel with in-tree KernelSU for Huawei Kirin 659 platforms.

[![Build](https://github.com/qsardor/android_kernel_huawei_hi6250/actions/workflows/main.yml/badge.svg)](https://github.com/qsardor/android_kernel_huawei_hi6250/actions)
[![KernelSU](https://img.shields.io/badge/KernelSU-v3.2.0--legacy-blue.svg)](https://github.com/rifsxd/KernelSU-Next)
[![License](https://img.shields.io/badge/License-GPL%20v2-green.svg)](LICENSE)

<p align="center">
  <img src="./docs/ksu_working.png" width="320" alt="KernelSU Working on Huawei P20 Lite Android 11" />
</p>

---

## 🎯 The "Why"

Standard upstream KernelSU dropped support for legacy non-GKI Linux 4.9 kernels, while generic KernelSU-Next v3.4.0+ breaks Huawei Kirin SELinux memory architecture. This project provides a fully patched, battery-optimized Linux 4.9.337 kernel with in-tree **KernelSU (Built-in Legacy Mode)**, Google BBR TCP congestion control, energy-aware schedutil CPU governor, and stripped OASES/BFM telemetry for Android 8 through Android 14+ GSIs.

---

## 📱 Device Compatibility

Tested and confirmed on **Huawei P20 Lite (`ANE-LX1` / `ANE-L21`)** running **Iceows Android 11 GSI (`treble_arm64_bvZ`)**. Fully compatible with all Hi6250 platforms:

| Model Codename | Marketing Name | Platform / SoC |
| :--- | :--- | :--- |
| **`Anne` / `ANE-xxx`** | Huawei P20 Lite / Nova 3e | Kirin 659 (Hi6250) |
| **`Leland` / `LLD-xxx`** | Honor 9 Lite | Kirin 659 (Hi6250) |
| **`Rhone` / `RNE-xxx`** | Huawei Mate 10 Lite / Nova 2i | Kirin 659 (Hi6250) |
| **`Bond` / `BND-xxx`** | Honor 7X | Kirin 659 (Hi6250) |
| **`Prague` / `PRA-xxx`** | Huawei P8 Lite 2017 / Honor 8 Lite | Kirin 655 (Hi6250) |
| **`Warsaw` / `WAS-xxx`** | Huawei P10 Lite | Kirin 658 (Hi6250) |

---

## ⚠️ Critical Flashing Instructions (Read Before Flashing)

> [!CAUTION]
> **NEVER FLASH VIA TWRP TERMINAL (`dd`) OR RECOVERY:**
> TWRP on Kirin 659 has broken reboot handlers and cannot clear the Bootloader Control Block (BCB). Flashing via `dd` directly to `/dev/block/.../by-name/kernel` bypasses bootloader state registration and traps the phone in a permanent **eRecovery (`4.9.148`) / TWRP loop**.
> 
> **You MUST flash strictly via Fastboot Mode.**

### 1. Enter Fastboot Mode (Hardware Key Combo)
1. Disconnect the USB cable.
2. Power off the phone completely (hold Power for 10 seconds).
3. **Press and HOLD `Volume Down`**.
4. While holding `Volume Down`, **plug the USB cable into your PC**.
5. The phone will vibrate and show the white **FASTBOOT & RESCUE MODE** screen.

### 2. Flash Kernel Image
```bash
# Windows (Automated)
flash.bat out_images\Phenix_KSU-permissive-220926.img

# Linux / WSL / macOS
fastboot flash kernel out_images/Phenix_KSU-permissive-220926.img
fastboot reboot
```

---

## 🧠 KernelSU Architecture & Versioning Notice

### The "v3.4.0 Update" Trap
On Linux 4.9 Kirin kernels, SELinux policy tables (`type_attr_map`, etc.) live in Huawei's proprietary **`pmalloc(selinux_pool)`** memory pool. 
* **Do NOT attempt to backport upstream generic KernelSU v3.4.0+ (GKI):** Generic v3.4.0 hooks `do_execveat_common` and uses `krealloc`/`kvfree` on `pmalloc` memory, causing memory corruption and `init: cannot execve('/vendor/bin/teecd'): Permission denied` bootloops.
* **The In-App Update Banner:** When opening the KernelSU-Next Manager app, a banner may state *"New version v3.4.0 is available, click to upgrade!"*. **This is strictly an in-app update prompt for the Manager APK, NOT a kernel requirement.** 
* The underlying kernel hook engine is **`v3.2.0/v3.3.0-legacy`**, which is the only 100% stable, proven implementation for Huawei Kirin Linux 4.9.

### Recommended Manager APK
Install the verified matching manager application:
* **KernelSU-Next Manager:** `out_images/KernelSU_Next_v3.2.0.apk` (or [Release v3.2.0](https://github.com/rifsxd/KernelSU-Next/releases/tag/v3.2.0))
* **Status:** `Working` (Checkmark)
* **Mode:** `BUILT-IN (LEGACY)`

### 💡 Treble GSI Superuser Compatibility Note
Phhusson-based Treble GSIs (Iceows, AndyCGYan, Lineage GSI) only place `su` at `/system/xbin/su` (PHH Superuser), while KernelSU's `sucompat` layer strictly hooks `/system/bin/su`. To enable KernelSU root for all third-party apps:
```bash
adb shell "su -c 'mount -o remount,rw / && ln -sf /system/bin/sh /system/bin/su'"
```
*(See [Section 6 of the Survival Guide](./docs/KIRIN659_SURVIVAL_GUIDE.md#6-gsi-treble-superuser-routing--app-root-compatibility) for technical breakdown).*

---

## ⚡ Quick Start: 1-Click Reproducible Build

```bash
git clone https://github.com/qsardor/android_kernel_huawei_hi6250.git
cd android_kernel_huawei_hi6250
chmod +x build.sh
./build.sh
```

`build.sh` automatically:
1. Downloads and validates the verified **ARM GCC 8.3 toolchain** (`gcc-arm-8.3-2019.03`).
2. Configures `phenix_defconfig` with BBR TCP, Schedutil EAS, and stripped OASES/BFM telemetry.
3. Compiles the kernel using all CPU cores (`-j$(nproc)`).
4. Assembles flashable boot images with verified Kirin memory offsets (`--base 0x00478000`) into `out_images/`.

---

## 🛡️ Recovery & Rollback

If you ever need to restore stock firmware:
1. Hold `Volume Down` and plug in USB to enter Fastboot Mode.
2. Restore your stock backup:
   ```bash
   fastboot flash kernel stock_kernel_backup.img
   fastboot reboot
   ```

---

## 📖 In-Depth Documentation

For the full architectural deep dive, bootloop autopsy, and recovery runbook:
* **[HiSilicon Kirin 659 Survival Guide & Runbook](./docs/KIRIN659_SURVIVAL_GUIDE.md)**: Exhaustive breakdown of Huawei's dual-kernel partition layout, PMIC watchdog traps, and SELinux `pmalloc` memory quirks.

---

## 👤 Credits & Engineering

**Architected and engineered by Q.S@RDOR & Antigravity.**

Licensed under the **GNU General Public License v2 (GPL-2.0)**.

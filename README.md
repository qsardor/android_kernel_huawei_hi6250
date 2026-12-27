<div align="center">

# Phenix Kernel — Huawei Kirin 659 (`hi6250`)

**Zero-blob Linux `4.9.337` kernel with in-tree KernelSU-Next `v3.4.2` & SusFS `v1.5.5`**

[![CI Build](https://github.com/qsardor/android_kernel_huawei_hi6250/actions/workflows/main.yml/badge.svg)](https://github.com/qsardor/android_kernel_huawei_hi6250/actions)
[![KernelSU-Next](https://img.shields.io/badge/KernelSU--Next-v3.4.2%20(UAPI%205)-2563eb?style=flat)](https://github.com/KernelSU-Next/KernelSU-Next)
[![SusFS](https://img.shields.io/badge/SusFS-v1.5.5-7c3aed?style=flat)](https://gitlab.com/simonpunk/susfs4ksu)
[![Zero-Blob](https://img.shields.io/badge/Block%20Blobs-0%20Prebuilt%20.S-16a34a?style=flat)](POSTMORTEM.md)
[![License](https://img.shields.io/badge/License-GPL--2.0-475569?style=flat)](COPYING)

<br />

<img src="./docs/ksu_working.png" width="320" alt="KernelSU-Next v3.4.2 running on Huawei P20 Lite (hi6250)" />

</div>

---

## Overview

Upstream KernelSU dropped legacy non-GKI Linux 4.9 support, and generic GKI kprobe hooks crash on Kirin 659's `pmalloc(selinux_pool)` allocator. **Phenix** is a hardware-verified Linux `4.9.337` kernel built specifically for HiSilicon Kirin 659 (`hi6250`) devices running Treble GSIs (such as LeaOS / LineageOS 18.1+).

### Key Engineering Highlights
- **Zero Closed-Source Block Blobs:** Eliminated all 11 pre-assembled Huawei `.S` block/bkops/freq_ctl blobs (`CONFIG_HISI_BLK=n`, `CONFIG_DEBUG_SPINLOCK=n`) with clean C guards across the block and filesystem layers.
- **Deep Debug & Telemetry Stripping:** Stripped 16+ debug, server, and EMUI-only bloat flags (`SLUB_DEBUG`, `LIVEPATCH`, `KALLSYMS_ALL`, `PM_DEBUG`, `HUAWEI_BFM`, `OASES`, `HWLOG_KERNEL`, `HW_NETFILTER_MODULE`, `LOG_JANK`, `STORAGE_ROFA`), shrinking the uncompressed `Image` by **1.70 MB** (`Image.gz` by **660 KB**).
- **KernelSU-Next v3.4.2 (`33355`) + SusFS v1.5.5:** Native LSM security hooks (`CONFIG_KSU_LSM_SECURITY_HOOKS=y`, `CONFIG_KSU_KPROBES_KSUD=n`), UAPI `5` + ioctls `98`/`99`, Hybrid Mount (`OverlayFS`), and silent SusFS stealth (`CONFIG_KSU_SUSFS_ENABLE_LOG=n`).
- **Storage, Memory & Network Modernization:** Default `deadline` eMMC scheduler, `lz4` / `zstd` ZRAM (broken `lz4hc` disabled), `interactive` CPU governor (fixing `schedutil` max-clock battery drain), Google **BBR** + **FQ**, ARM64 **eBPF JIT**, and `ChaCha20-Poly1305` crypto.

---

## Verified Hardware Benchmarks

Measured live on **Huawei P20 Lite (`ANE-LX1`, Kirin 659, LeaOS Android 11 GSI)**:

| Metric | Stock / Baseline (`#5`) | Phenix Zero-Blob (`#9`) | Delta |
| :--- | :--- | :--- | :--- |
| **Uncompressed `Image`** | `38,559,752` bytes | `36,775,944` bytes | **-1.70 MB** |
| **Compressed `Image.gz`** | `14,085,478` bytes | `13,410,123` bytes | **-660 KB** |
| **Prebuilt `.S` Block Blobs** | 11 blobs (`DEBUG_SPINLOCK=y`) | **0 blobs** (`DEBUG_SPINLOCK=n`) | Eliminated |
| **128 MB Cold Read (`mmcblk0`)** | 184 MB/s (`row`) | **215 MB/s** (`deadline`, 512 KB RA) | **+16.8%** |
| **128 MB Fsync Write (`mmcblk0`)** | 169 MB/s (`row`) | **167–173 MB/s** (`deadline`) | Parity / faster |
| **ZRAM (`lz4`, 48 MB ELF corpus)** | `lz4hc` broken (`err=-22`) | **66 MB/s W / 278 MB/s R** (1.92x) | Stable |
| **Idle CPU / Thermal** | Stuck @ 1.71 / 2.36 GHz (`schedutil`) | **480 MHz** LITTLE, ~32–33 °C (`interactive`) | Positive USB charge |

---

## Supported Devices (`hi6250`)

Tested directly on **Huawei P20 Lite (`ANE-LX1` / `ANE-L21`)**. Compatible with Hi6250 platforms sharing the Kirin 65x/659 kernel tree:

| Codename | Device | SoC |
| :--- | :--- | :--- |
| **`anne`** (`ANE-xxx`) | Huawei P20 Lite / Nova 3e | Kirin 659 |
| **`leland`** (`LLD-xxx`) | Honor 9 Lite | Kirin 659 |
| **`rhone`** (`RNE-xxx`) | Huawei Mate 10 Lite / Nova 2i | Kirin 659 |
| **`bond`** (`BND-xxx`) | Honor 7X | Kirin 659 |
| **`prague`** (`PRA-xxx`) | Huawei P8 Lite 2017 / Honor 8 Lite | Kirin 655 |
| **`warsaw`** (`WAS-xxx`) | Huawei P10 Lite | Kirin 658 |

---

## Flashing Instructions

> [!CAUTION]
> **Flash strictly to the `kernel` partition via Fastboot.**
> Never flash to `boot` and never use `dd` from TWRP — TWRP on Kirin 659 cannot clear the Bootloader Control Block (BCB), which causes an eRecovery / TWRP bootloop.

### 1. Enter Fastboot Mode
1. Power off the device completely (hold Power for 10 seconds) with USB disconnected.
2. Hold **Volume Down** and connect the USB cable to your PC until **FASTBOOT & RESCUE MODE** appears.

### 2. Flash the Image
```bash
# Direct Fastboot (recommended)
fastboot flash kernel Phenix_KSU-permissive-YYYYMMDD-<sha>.img
fastboot reboot
```
Helper scripts (`flash.bat` for Windows, `./flash.sh` for Linux/macOS/WSL with SHA256 verification) and a pinned **AnyKernel3** ZIP are also included in every release package.

### 3. Treble GSI Root Bridge (Optional)
Phhusson-based GSIs place `su` at `/system/xbin/su`, while KernelSU hooks `/system/bin/su`. If third-party apps don't see root, run once:
```bash
adb shell "su -c 'mount -o remount,rw / && ln -sf /system/bin/sh /system/bin/su'"
```

### Rollback
```bash
fastboot flash kernel stock_kernel_backup.img
fastboot reboot
```

---

## Building

### Cloud CI (GitHub Actions)
Every push or manual dispatch runs `.github/workflows/main.yml` on `ubuntu-24.04` via `./build.sh --ci` (ARM GCC 8.3 + `ccache`), enforces all 7 Kirin 659 invariants, verifies the KernelSU-Next Manager APK SHA256, and outputs Permissive/Enforcing `.img` files plus Standalone and AnyKernel3 `.zip` packages.

### Local Build (Linux / WSL2 ext4)
Clone on a case-sensitive Linux filesystem (`ext4`, not NTFS) to avoid `netfilter` case collisions:
```bash
git clone https://github.com/qsardor/android_kernel_huawei_hi6250.git
cd android_kernel_huawei_hi6250
chmod +x build.sh

./build.sh --check-config   # Verify Kirin 659 invariants without compiling
./build.sh --fast           # Incremental permissive .img build
./build.sh --defconfig      # Clean defconfig refresh + full release package
```

---

## Companion Scripts & Diagnostics

| Path | Purpose |
| :--- | :--- |
| `tools/service.d/01_zram_bbr.sh` | Applies `interactive` governor, `deadline` + `512 KB` read-ahead, `lz4` 2 GB ZRAM, and `bbr` + `fq` on boot |
| `tools/service.d/03_nosim_modem_sleep.sh` | Optional battery saver for Wi-Fi-only / no-SIM devices |
| `tools/diagnostics/verify_device.sh` | Live ADB telemetry audit (kernel version, CPU clocks, eMMC I/O, ZRAM, BBR, eBPF JIT, battery) |

---

## Documentation

| Document | Contents |
| :--- | :--- |
| **[POSTMORTEM.md](POSTMORTEM.md)** | Full 16-incident hardware post-mortem (partition split, `pmalloc`, `schedutil` drain, `lz4hc` bug, Zero-Blob elimination, Flash-era audit) |
| **[docs/KIRIN659_SURVIVAL_GUIDE.md](docs/KIRIN659_SURVIVAL_GUIDE.md)** | Hardware architecture manual, memory offsets, optional debug toggles, and recovery runbook |
| **[AGENTS.md](AGENTS.md)** | Machine-enforced Kirin 659 build invariants (`./build.sh --check-config`) |

---

## License

Licensed under the **GNU General Public License v2 (GPL-2.0)**. See [COPYING](COPYING).

# AGENTS.md — HiSilicon Kirin 659 (`hi6250`) Kernel Engineering Instructions

This repository builds **Linux 4.9.337-Phenix** with in-tree **KernelSU-Next v3.4.2 (`33355`, UAPI 5)** and **SusFS v1.5.5** for Huawei Kirin 659 (`hi6250`) devices.

---

## 1. Repository Map

| Path | Purpose |
| :--- | :--- |
| `arch/arm64/configs/phenix_defconfig` | Canonical kernel config (`interactive` default, BBR default, ARM64 eBPF JIT enabled, `CONFIG_HISI_BLK=n, CONFIG_HISI_BLOCK_FREQUENCE_CONTROL=n, CONFIG_DEBUG_SPINLOCK=n, CONFIG_DEFAULT_DEADLINE=y (Zero-Blob)` ABI kept, BFM/OASES/HW_NETFILTER disabled, KSU + SusFS enabled). |
| `drivers/kernelsu/` | In-tree KernelSU-Next v3.4.2 (`KERNEL_SU_UAPI_VERSION=5`, LSM security hooks, ioctls 98 & 99). |
| `fs/susfs.c` & `include/linux/susfs*.h` | SusFS v1.5.5 non-GKI Linux 4.9 backport (`prctl(0xDEADBEEF)` bridge; `CONFIG_KSU_SUSFS_ENABLE_LOG=n` in production). |
| `drivers/connectivity/hisi/platform/pm/plat_pm_wlan.c` | Hi1102 Wi-Fi PM driver (wakelock `OAL_IO_PRINT` spam silenced at lines 752, 1174, 1442). |
| `drivers/watchdog/hisi_sp805_wdt.c` & `kernel/huawei_init_watchdog.c` | Watchdog `printk` noise silenced (`dev_info` → `dev_dbg`, `pr_info` → `pr_info_once`). |
| `scripts/fetch-latest-wireguard.sh` | Fetches WireGuard compat source with automatic GitHub mirror fallback when `git.zx2c4.com` resets. |
| `build.sh` | Single-source-of-truth builder for local and CI (`--fast`, `--ci`, `--check-config`, pinned AnyKernel3 SHA, KSU APK SHA256, ISO `YYYYMMDD-<sha>` tags). |
| `.github/workflows/main.yml` | GitHub Actions pipeline on `ubuntu-24.04` delegating directly to `./build.sh --ci`. |
| `tools/anykernel3/anykernel.sh` | AnyKernel3 configuration targeting `/dev/block/bootdevice/by-name/kernel`. |
| `tools/flasher/` | `flash.sh` & `flash.bat` Fastboot flashers selecting newest image by mtime, verifying SHA256, targeting `kernel` (never `boot`). |
| `tools/service.d/` | Production `/data/adb/service.d/` boot scripts (`01_zram_bbr.sh`, `02_wireless_adb.sh`). |
| `tools/diagnostics/` | Empirical verification tools (`verify_device.sh` checking BPF JIT/ZRAM/KSU/SusFS/watchdog noise, `test_susfs_real.c`). |
| `POSTMORTEM.md` | Empirical post-mortem of all hardware traps, mistakes, and verified solutions. |
| `docs/KIRIN659_SURVIVAL_GUIDE.md` | Full Kirin 659 architecture & recovery runbook. |

---

## 2. Hard Invariants (Non-Negotiable — Machine-Enforced by `./build.sh --check-config`)

1. **Partition Law:** Always flash to `kernel` (`fastboot flash kernel <img.img>`). NEVER flash to `boot` and NEVER `dd` from TWRP (breaks `misc` BCB and causes eRecovery loops).
2. **SELinux `pmalloc` Law:** Kirin 659 allocates SELinux tables in `pmalloc(selinux_pool)`. Keep `CONFIG_KSU_LSM_SECURITY_HOOKS=y` and `CONFIG_KSU_KPROBES_KSUD=n` (do not enable kprobe-based hooks or call `krealloc`/`kvfree` on SELinux policy structures). Note: `CONFIG_KSU_MANUAL_HOOK` / `CONFIG_KSU_KPROBES_HOOK` are **not** real Kconfig symbols in this tree.
3. **CPU Governor Law:** Keep `CONFIG_CPU_FREQ_DEFAULT_GOV_INTERACTIVE=y` and `CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=n`. `schedutil` triggers `SCHED_CPUFREQ_RT_DL` max-clock locking (1.71 GHz / 2.36 GHz) on Android 11+ Treble GSIs.
4. **Telemetry & Flash Wear Ban:** Keep `CONFIG_HUAWEI_BFM`, `CONFIG_HW_BFMR_HISI`, `CONFIG_USE_BOOTFAIL_RECOVERY_SOLUTION`, `CONFIG_OASES`, `CONFIG_HUAWEI_KSTATE`, `CONFIG_HWLOG_KERNEL`, and `CONFIG_HW_NETFILTER_MODULE` disabled (keep `CONFIG_LOG_EXCEPTION=y`).
5. **Dual-Track Live-Test Mandate:** Never push untested kernel or defconfig changes to `main`. Compile in a clean Linux ext4 worktree (e.g., WSL2 `/root/hi6250_work/android_kernel_huawei_hi6250`), flash via Fastboot to physical hardware, run `tools/diagnostics/verify_device.sh`, and only push after hardware verification passes.
6. **Zero-Blob & Spinlock Law:** Keep `CONFIG_HISI_BLK=n`, `CONFIG_HISI_BLOCK_FREQUENCE_CONTROL=n`, `CONFIG_DEBUG_SPINLOCK=n`, and `CONFIG_DEFAULT_DEADLINE=y`. All 11 Huawei pre-assembled `.S` block/bkops/freq_ctl blobs are eliminated (with C guards in `blkdev.h`, `partition-generic.c`, `dm-row.c`, `direct-io.c`, `f2fs/data.c`), allowing `CONFIG_DEBUG_SPINLOCK=n` for lower runtime overhead and faster eMMC I/O.
7. **ZRAM `lz4hc` Ban:** Keep `CONFIG_CRYPTO_LZ4HC=n` (Linux 4.9 `lib/lz4/lz4hc_compress.c` fails ZRAM decompression with `err=-22` / `Buffer I/O error` on real ELF pages; use `lz4` or `zstd`).
8. **Engine-First Scope:** Deliver a clean, bug-free kernel engine. Userspace tweaks belong in KernelSU modules or `/data/adb/service.d/`, not kernel bloat.

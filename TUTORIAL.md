# The Definitive Engineering Guide to Huawei HiSilicon Kirin 659 (Hi6250)
### Kernel Hacking, KernelSU Integration, Hardware Telemetry Stripping, and Performance Optimization

> **Author:** Sardor & Antigravity Swarm Architecture  
> **Platform:** HiSilicon Kirin 659 / Hi6250 (ARM64 / `aarch64`)  
> **Target Devices:** Huawei P20 Lite (`ANE-L21`), Honor 9 Lite (`LLD`), Mate 10 Lite (`RNE`), Honor 7X (`BND`), P8 Lite 2017 (`PRA`), P10 Lite (`WAS`)  
> **OS Target:** Android 8.0 through Android 14+ Treble GSIs (AOSP / LineageOS)

---

## 📌 Executive Summary

Developing custom kernels and obtaining modern root on Huawei HiSilicon hardware is notoriously hostile. Most developers online run into bootloops, bricked recoveries, broken Wi-Fi, or random reboots because standard Android conventions (Qualcomm / MediaTek) completely break on Kirin.

This guide provides the **exact, empirical solutions** to every undocumented trap, hardware quirk, and kernel bug discovered on the Hi6250 platform.

---

## 🏗️ Chapter 1: The Partition Trap (`kernel` vs `boot`)

### 1.1 The Kirin Partition Architecture
On standard Android devices, the kernel and initial ramdisk are combined into a single `boot.img` and flashed to `/dev/block/.../by-name/boot`.
**Huawei EMUI 8/9 completely abandons this standard:**
* **`kernel`** (`/dev/block/platform/hi_mci.0/by-name/kernel`, pointing to `mmcblk0p31`): Holds the pure `Image.gz` binary and the `mkbootimg` header.
* **`ramdisk`** (`/dev/block/platform/hi_mci.0/by-name/ramdisk`): Holds the root filesystem and `init`.
* **`recovery_ramdisk`** (`mmcblk0p33`): Holds standard EMUI recovery.
* **`erecovery_ramdisk`** (`mmcblk0p29`): Holds Huawei Emergency Recovery (triggered when USB is connected).

### 1.2 The #1 Brick Mistake
If you run:
```bash
fastboot flash boot your_kernel.img   # ❌ WRONG! WILL SOFT-BRICK
```
The device will fail to boot and dump into eRecovery. 
**The mandatory rule for HiSilicon:**
```bash
fastboot flash kernel your_kernel.img  # ✅ CORRECT!
```

### 1.3 How to Dual-Boot Recovery (TWRP & Stock)
Because Huawei has separate `recovery_ramdisk` and `erecovery_ramdisk` partitions:
* Flash TWRP to `erecovery_ramdisk`:
  ```bash
  fastboot flash erecovery_ramdisk twrp.img
  ```
* **To boot TWRP:** Keep USB plugged into PC, hold `Volume Up` + `Power`.
* **To boot Stock Recovery:** Unplug USB, hold `Volume Up` + `Power`.

---

## ⚡ Chapter 2: The KernelSU Non-GKI & UAPI v4 Mystery

### 2.1 Why Official Upstream KernelSU-Next Fails on 4.9
If you attempt to clone the latest `KernelSU-Next/KernelSU-Next` and drop it into a Linux 4.9 Kirin tree, the build immediately aborts with:
`undefined reference to ksu_input_hook`, `ksu_vfs_read_hook`, etc.

**The Root Cause:**
Modern KernelSU-Next assumes Generic Kernel Image (GKI, Linux 5.10+) or modern 4.14+ VFS structs. In Linux 4.9 (specifically Huawei's 4.4-derived vendor tree), `do_execveat`, `vfs_read`, and `vfs_write` use completely different function signatures.

### 2.2 The Solution: Ultra-Legacy Syscall Table Hooking
The `backslashxx/KernelSU` tree solves this by completely bypassing the incompatible VFS layer:
1. **Syscall Table Hooking (`drivers/kernelsu/hook/syscall_table_hook_arm64.c`):** Intercepts system calls directly at the ARM64 syscall dispatcher table rather than in VFS.
2. **Ultra-Legacy LSM Hooks (`drivers/kernelsu/hook/lsm_hooks_ultralegacy.c`):** Adapts Linux Security Module hooks for pre-4.14 kernels.
3. **Huawei SELinux Struct Incompatibility Fix (`sepolicy.c`):**
   * Linux 4.4/4.9 SELinux internals use `db->type_attr_map`, whereas newer kernels use `type_attr_map_array`.
   * Huawei EMUI patches `ebitmap_init` to require a second boolean parameter:
     ```c
     // Upstream KernelSU (Fails on Huawei):
     ebitmap_init(&db->type_attr_map[value - 1]);

     // Huawei EMUI Fix:
     ebitmap_init(&db->type_attr_map[value - 1], 0);
     ```
4. **Kconfig Dependency Pruning:**
   KernelSU `depends on KPROBES`. In stock Kirin `phenix_defconfig`, `CONFIG_KPROBES` was disabled. `make olddefconfig` silently stripped `CONFIG_KSU=y`. You **must** explicitly append both:
   ```ini
   CONFIG_KPROBES=y
   CONFIG_KSU=y
   ```

---

## 🔍 Chapter 3: Undocumented Hardware Bugs Discovered

During our live audits of the running kernel, we uncovered four hidden flaws that degrade battery, performance, and hardware lifespan:

### 3.1 The Wi-Fi Wakelock Printk Storm (`drivers/connectivity/hisi/`)
* **The Bug:** In `drivers/connectivity/hisi/platform/pm/plat_pm_wlan.c`, debug prints were left active at lines 752, 1174, and 1442:
  ```c
  OAL_IO_PRINT("wifi wakeup cmd send,wakelock cnt %lu\n", ...);
  OAL_IO_PRINT("wifi sleep cmd send ,wakelock cnt %lu\n", ...);
  ```
* **The Consequence:** Every single time a background network packet or beacon is processed, the Wi-Fi chip wakes up the CPU, acquires console locks, and writes to `dmesg`. Over **140 wakeups occurred in just 3 minutes**, causing severe battery drain and lock contention.
* **The Fix:** Comment out lines 752, 1174, and 1442 in `plat_pm_wlan.c`.

### 3.2 Huawei OASES Anti-Root Inline Hooking Bloat (`drivers/oases/`)
* **The Bug:** `CONFIG_OASES=y` was compiled into the kernel.
* **What it does:** OASES is Baidu/Huawei's dynamic kernel patching framework. It allocates static PLTs in the kernel text and injects inline hooks into system calls.
* **The Conflict:** Having OASES active alongside KernelSU means **two independent frameworks are modifying function pointers in ring 0**, risking race conditions, memory leaks, and latency jitter.
* **The Fix:** Completely disable `CONFIG_OASES`, `CONFIG_OASES_SIGNATURE_SUPPORT`, and `CONFIG_OASES_STATIC_PLTS`.

### 3.3 The eMMC Flash Wear Loop (`CONFIG_HUAWEI_BFM`)
* **The Bug:** Huawei's Boot Fail Monitor (`hw_bfm`) expects proprietary EMUI userspace daemons to report boot success. On clean AOSP Treble GSIs, those daemons don't exist.
* **The Consequence:** The kernel concludes that every boot has failed, continuously dumping error logs to `/dev/block/.../bootfail_info` on the internal eMMC flash chip.
* **The Fix:** Disable `CONFIG_HUAWEI_BFM`.

### 3.4 Missing 2GB ZRAM on Treble GSIs
* **The Finding:** `cat /proc/swaps` showed **0 kB Swap**.
* **The Consequence:** On 3GB and 4GB RAM devices, running modern Android 11+ without ZRAM causes the Low Memory Killer (LMK) to aggressively kill background apps.
* **The Fix:** Enable 2GB LZ4 ZRAM:
  ```bash
  echo lz4 > /sys/block/zram0/comp_algorithm
  echo 2147483648 > /sys/block/zram0/disksize
  mkswap /dev/block/zram0
  swapon /dev/block/zram0
  ```

---

## 🚀 Chapter 4: Modernizing CPU & Network Performance

### 4.1 Enabling Energy-Aware Scheduling (`schedutil`)
Stock Kirin 659 ran legacy `interactive` on the LITTLE cluster (1.7 GHz) and `ondemand` on the big cluster (2.36 GHz).
* In `arch/arm64/configs/phenix_defconfig`:
  ```ini
  CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y
  ```
* Android 11’s PELT scheduler can now dynamically scale cluster frequencies directly, eliminating UI micro-stutters and reducing standby power.

### 4.2 Enabling Google BBR TCP Congestion Control
* In `arch/arm64/configs/phenix_defconfig`:
  ```ini
  CONFIG_TCP_CONG_BBR=y
  CONFIG_DEFAULT_TCP_CONG="bbr"
  ```
* BBR actively models real-time bandwidth and min-RTT, eliminating bufferbloat on lossy Wi-Fi and LTE connections.

---

## 🛠️ Chapter 5: 1-Click Reproducible Build Pipeline

### 5.1 Clone & Build
```bash
git clone https://github.com/qsardor/android_kernel_huawei_hi6250.git
cd android_kernel_huawei_hi6250
chmod +x build.sh
./build.sh
```

### 5.2 What `build.sh` Does Automatically:
1. Detects and auto-downloads the verified **ARM GCC 8.3 toolchain** (`gcc-arm-8.3-2019.03-x86_64-aarch64-linux-gnu`).
2. Applies `KCFLAGS="-w"` to prevent legacy pointer mismatches from halting compilation.
3. Compiles `out/arch/arm64/boot/Image.gz` using all available CPU cores (`make -j16`).
4. Uses `tools/mkbootimg` with the exact Kirin 659 hardware offsets:
   ```bash
   tools/mkbootimg --kernel out/arch/arm64/boot/Image.gz \
     --base 0x00478000 \
     --kernel_offset 0x00008000 \
     --ramdisk_offset 0x0ff88000 \
     --second_offset 0x00e88000 \
     --tags_offset 0x07988000 \
     --header_version 0 \
     --cmdline "loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 androidboot.selinux=permissive buildvariant=user" \
     --output out_images/Phenix_KSU-permissive-<date>.img
   ```

---

## 🚑 Chapter 6: Emergency Rollback & Recovery

Always keep a copy of your stock kernel backup on your host PC:
```bash
# If the phone ever loops:
1. Unplug phone, hold Volume Down, plug into PC (Enters FASTBOOT & RESCUE MODE).
2. fastboot flash kernel stock_kernel_backup.img
3. fastboot reboot
```

You are now in full control of your Kirin 659 device with zero guesswork, zero bloat, and peak performance.

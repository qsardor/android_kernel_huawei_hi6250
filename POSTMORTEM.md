# HiSilicon Kirin 659 (Hi6250) Engineering Post-Mortem: Traps, Mistakes, and Solutions

> **Authored by Antigravity & Q.S@RDOR**  
> **Platform:** HiSilicon Kirin 659 / Hi6250 (`aarch64`)  
> **Target Devices:** Huawei P20 Lite (`ANE-LX1`/`ANE-L21`), Honor 9 Lite (`LLD`), Mate 10 Lite (`RNE`), Honor 7X (`BND`), P8 Lite 2017 (`PRA`), P10 Lite (`WAS`)  
> **Target Kernel:** Linux 4.9.337-Phenix with in-tree KernelSU-Next v3.4.2 & SusFS 1.5.5

---

## 📌 Introduction

Building a modern custom kernel with kernel-level root (KernelSU-Next) and stealth capabilities (SusFS) on legacy HiSilicon Kirin 659 hardware is an exceptionally hostile engineering challenge. Standard Android assumptions—derived from Qualcomm Snapdragon or MediaTek Helio platforms—repeatedly fail on Kirin due to proprietary bootloader invariants, split partition schemas, non-standard memory allocators (`pmalloc`), and vendor-specific power management.

This document serves as the **definitive, empirical engineering post-mortem**. It records every critical error, mistake, dead-end, and hardware trap encountered during development, along with the precise root causes and verifiable solutions implemented.

---

## 📑 Incident & Failure Index

| # | Failure / Trap Name | Failure Domain | Impact | Root Cause Summary |
| :- | :--- | :--- | :--- | :--- |
| **1** | **The Partition Layout Trap** | Bootloader / Fastboot | Soft-brick into eRecovery | Kirin splits kernel and ramdisk into separate eMMC partitions; flashing to `boot` corrupts partition header. |
| **2** | **The TWRP & BCB Loop Trap** | Recovery / BCB | Permanent recovery bootloop | TWRP `dd` command does not clear the Bootloader Control Block in `misc` partition. |
| **3** | **The SELinux `pmalloc` Trap** | Kernel Memory / LSM | Bootloop & Heap Corruption | Upstream GKI KernelSU calls `krealloc`/`kvfree` on Huawei's static `pmalloc` security pool. |
| **4** | **Manager Update Required Warning** | Userspace UAPI / ioctl | Red UI error in Manager | KernelSU-Next v3.4.2 expects UAPI 5 and ioctls 98/99 for hook mode and version reporting. |
| **5** | **SusFS 1.5.5 Linux 4.9 Backport** | VFS / Syscall Bridge | Compilation errors & Panics | Modern SusFS assumes GKI 5.10+ `statx`, `mnt_id`, and tracepoints absent in Linux 4.9. |
| **6** | **The Fatal `schedutil` Battery Drain** | CPUFreq / Power | 600–800 mA idle drain, phone hot | `schedutil` RT DL flag locks all 8 cores at 1.71 GHz & 2.36 GHz due to background Android 11 timers. |
| **7** | **LCD Backlight Stay-Awake Drain** | Android Framework | 200–300 mA extra drain | Developer options `stay_on_while_plugged_in` kept display active during USB charging. |
| **8** | **Huawei BFM Watchdog Spin** | Watchdog / Blackbox | 100% CPU lockup & flash wear | `rdr_bootcheck.c` spins infinitely waiting for EMUI stock daemons on clean AOSP GSIs. |
| **9** | **Wi-Fi Wakelock Printk Storm** | Connectivity Driver | Standby sleep prevention | Debug `OAL_IO_PRINT` spam in `plat_pm_wlan.c` caused 140+ CPU wakeups in 3 minutes. |
| **10** | **Huawei OASES Anti-Root Conflict** | Security / Ring-0 | Syscall deadlock & freeze | Huawei/Baidu dynamic kernel patching framework injected conflicting inline syscall hooks. |
| **11** | **Treble GSI Root Path Mismatch** | Android Root Routing | Apps report "Not Rooted" | PHH GSIs place su at `/system/xbin/su`, while KernelSU intercepts `/system/bin/su`. |
| **12** | **Premature Cloud Push Trap** | Engineering Methodology | Regressions in remote tree | Relying on static compile or GitHub Actions CI without prior local on-device hardware verification. |
| **13** | **WireGuard `zx2c4` Reset Trap** | Build / Network | `net/wireguard/Kconfig` missing | `git.zx2c4.com` resets TLS connections; build fails unless a GitHub mirror fallback is configured. |
| **14** | **Prebuilt `.S` `DEBUG_SPINLOCK` ABI Trap** | Linker / Vendor Blobs | `undefined reference to __raw_spin_lock_init` | Huawei's closed-source pre-assembled `.S` block blobs (`hisi-blk-*.S`, `hisi_freq_ctl.S`) require `CONFIG_DEBUG_SPINLOCK=y` ABI. |
| **15** | **ZRAM `lz4hc` Decompression Bug (`err=-22`)** | Memory / ZRAM | `Buffer I/O error` on swap read | Linux 4.9.337 `lz4hc` ZRAM backend fails decompression (`err=-22`) on real ELF pages; `lz4` (66/278 MB/s) & `zstd` (2.47x) pass cleanly. |

---

## 🛠️ Deep Dive: Incidents, Root Causes & Proven Fixes

---

### Incident 1: The Partition Layout Trap (`kernel` vs `boot`)

#### 🛑 The Error
Following standard Qualcomm/MediaTek instructions:
```bash
fastboot flash boot Phenix_KSU.img
fastboot reboot
```
The device soft-bricks immediately, vibrating once and rebooting into **Huawei eRecovery** with the message *"Type: System error"*.

#### 🔍 Root Cause Analysis
Huawei EMUI completely abandons the Android Open Source Project standard `boot.img` partition layout:
1. On standard devices, the kernel binary (`Image.gz`), device tree (`dtb`), and ramdisk are combined into `boot.img` and written to `/dev/block/.../by-name/boot`.
2. On Kirin 659:
   - **`kernel`** (`/dev/block/bootdevice/by-name/kernel`, pointing to `mmcblk0p31`): Holds the pure `Image.gz` binary wrapped in a raw `mkbootimg` header.
   - **`ramdisk`** (`/dev/block/bootdevice/by-name/ramdisk`, pointing to `mmcblk0p32`): Holds `init` and the Android root filesystem.
Flashing an image to `boot` writes to an invalid or legacy offset, breaking the boot sequence.

#### ✅ The Fix
Always flash strictly to the `kernel` partition:
```bash
fastboot flash kernel Phenix_KSU-permissive.img
fastboot reboot
```
For AnyKernel3 recovery zips, configure `anykernel.sh` with:
```bash
block=/dev/block/bootdevice/by-name/kernel;
is_slot_device=0;
ramdisk_available=0;
```

---

### Incident 2: The TWRP & Bootloader Control Block (BCB) Emergency Trap

#### 🛑 The Error
Attempting to flash or restore a kernel from inside TWRP terminal or custom recovery script via:
```bash
dd if=/sdcard/kernel.img of=/dev/block/bootdevice/by-name/kernel
reboot
```
The device reboots straight back into TWRP recovery. Executing `fastboot reboot` from PC also loops back into TWRP or eRecovery permanently.

#### 🔍 Root Cause Analysis
The Huawei fastboot bootloader reads boot commands from the Bootloader Control Block (BCB) located in the **`misc`** partition (`/dev/block/bootdevice/by-name/misc` / `mmcblk0p28`). When booting into recovery, the bootloader arms a persistent flag (`boot-recovery`). Stock recovery clears this block upon a successful boot or OTA install. TWRP does **not** clear the BCB block, leaving the hardware locked into a permanent recovery loop.

#### ✅ The Fix
1. **Never use TWRP `dd` to write kernel partitions.** Always use Fastboot mode from a connected PC.
2. **If trapped in a BCB loop:** Open TWRP terminal or ADB shell and zero out the command block in `misc`:
   ```bash
   dd if=/dev/zero of=/dev/block/bootdevice/by-name/misc bs=2048 count=1
   reboot
   ```
3. **The Dual-Recovery Trick:** Huawei maintains two distinct recovery partitions:
   - `recovery_ramdisk` (`mmcblk0p33`): Stock EMUI Recovery.
   - `erecovery_ramdisk` (`mmcblk0p29`): Emergency Recovery.
   Flash TWRP strictly to `erecovery_ramdisk`:
   ```bash
   fastboot flash erecovery_ramdisk twrp.img
   ```
   - **Boot TWRP:** Keep USB plugged into PC, hold `Volume Up` + `Power`.
   - **Boot Stock Recovery (Safe Reset):** Unplug USB, hold `Volume Up` + `Power`.

---

### Incident 3: The SELinux `pmalloc` Trap & Heap Corruption

#### 🛑 The Error
Integrating generic upstream KernelSU-Next v3.4.0+ into Linux 4.9 source. The kernel builds without errors, but upon booting the device enters a bootloop. Serial/logcat outputs show:
```text
init: cannot execve('/vendor/bin/teecd'): Permission denied
Kernel panic - not syncing: Attempted to kill init! exitcode=0x0000000b
```

#### 🔍 Root Cause Analysis
Upstream KernelSU designed for modern GKI kernels uses kprobes or dynamically modifies SELinux data structures (`type_attr_map`, `avtab`). On generic kernels, SELinux policy memory is allocated via standard kernel slab/vmalloc.
On **HiSilicon Kirin kernels**, Huawei engineers implemented a custom, contiguous physical memory pool called **`pmalloc(selinux_pool)`**:
* Memory allocated by `pmalloc` cannot be resized via `krealloc()`.
* Memory allocated by `pmalloc` cannot be freed via `kvfree()` or `kfree()`.
Generic KernelSU hooks in `do_execveat_common` and SELinux modification functions attempted to execute `krealloc` and `kvfree` on pointers inside `selinux_pool`, instantly triggering memory management unit (MMU) faults, corrupted policy memory, and killing `init`.

#### ✅ The Fix
1. Abandon all GKI dynamic SELinux rewriting and kprobe hooks.
2. Implement **in-tree manual LSM hooks** directly in `security/selinux/hooks.c`:
   - Intercept credentials in `ops->bprm_set_creds`.
   - Intercept file permissions in `ops->file_permission`.
3. Read SELinux data structures without modifying `pmalloc` table addresses, completely preserving memory integrity.

---

### Incident 4: The KernelSU-Next Manager "Kernel Update Required" Warning

#### 🛑 The Error
After successfully compiling KernelSU and booting into Android 11, opening the official KernelSU-Next Manager app displays:
- A red warning card: *"Kernel update required (Kernel UAPI: 4, Manager UAPI: 5)"*.
- Root status marked with yellow or hook mode as *"Unknown"*.

#### 🔍 Root Cause Analysis
KernelSU-Next Manager v3.4.2 introduced `managerUAPIVersion = 5` and two custom ioctl calls to query kernel state:
- ioctl `98` (`KSU_IOCTL_GET_HOOK_MODE`): Expected to return string `"Manual"` for legacy non-kprobes kernels.
- ioctl `99` (`KSU_IOCTL_GET_VERSION_TAG`): Expected to return string `"v3.4.2"`.
Because the kernel only answered standard Weishu KernelSU ioctls (UAPI 4), the Manager assumed the kernel was outdated. Furthermore, upstream checks Weishu's official APK signing key, while KernelSU-Next uses an independent keystore.

#### ✅ The Fix
1. Update `drivers/kernelsu/include/uapi/supercall.h`:
   ```c
   #define KERNEL_SU_UAPI_VERSION 5
   #define EVENT_SERVICES 4

   #define KSU_IOCTL_GET_HOOK_MODE _IOC(_IOC_READ, 'K', 98, sizeof(struct ksu_get_hook_mode_cmd))
   #define KSU_IOCTL_GET_VERSION_TAG _IOC(_IOC_READ, 'K', 99, sizeof(struct ksu_get_version_tag_cmd))
   ```
2. Implement handlers in `drivers/kernelsu/supercall/dispatch.c`:
   - Return `"Manual"` for ioctl 98.
   - Return `"v3.4.2"` for ioctl 99.
3. Configure KernelSU-Next keystore in `drivers/kernelsu/Makefile`:
   ```makefile
   CFLAGS_ksu.o += -DKSU_VERSION=33355
   KSU_EXPECTED_SIZE := 0x3e6
   KSU_EXPECTED_HASH := 79e590113c4c4c0c222978e413a5faa801666957b1212a328e46c00c69821bf7
   ```
Manager card immediately turns green: **`😊 Working` | `BUILT-IN (LEGACY)` | `v3.4.2 (33355-5)` | `Hook mode: Manual`**.

---

### Incident 5: SusFS 1.5.5 Integration on Linux 4.9

#### 🛑 The Error
Attempting to apply upstream SusFS 1.5.5 GKI patches to Linux 4.9 results in compile failures:
```text
fs/stat.c: error: unknown field 'mnt_id' specified in initializer
fs/namespace.c: error: implicit declaration of function 'vfs_statx'
```

#### 🔍 Root Cause Analysis
Modern SusFS was architected for Linux 5.10+ / 6.1+ GKI kernels, relying heavily on:
* `statx` system calls and mount identifiers (`mnt_id`).
* Modern mount namespace isolation hooks.
* GKI tracepoint hooking mechanisms.
Linux 4.9 lacks these kernel abstractions entirely.

#### ✅ The Fix
1. Adapt SusFS 1.5.5 specifically for Linux 4.9 structures:
   - Hook into `fs/dcache.c`, `fs/open.c`, and `fs/proc/base.c` via manual inline checks.
   - Route path hiding through the `ksu_susfs` manual bridge.
2. Implement the `prctl(0xDEADBEEF, ...)` userspace communication bridge.
3. Verify stability via empirical multi-threaded test harness (`test_susfs_real.c`):
   - 20 concurrent threads calling `prctl(0xDEADBEEF)`.
   - Verified magic response: `0x55534653` (`USFS`).
   - Verified 0 slab memory leakage (stable at 138,300 kB) and zero deadlocks.

---

### Incident 6: The Fatal Schedutil RT DL Flag Lockup & Rapid Battery Drain

#### 🛑 The Error
After setting `schedutil` governor in defconfig and `/data/adb/service.d/01_zram_bbr.sh`, the phone experienced disastrous battery life:
* Battery drained rapidly from 100% to 0%.
* Connected to a standard 500 mA PC USB port, the battery continued to discharge at **~700 mA**.
* The device remained constantly warm to the touch even with the screen off.

#### 🔍 Root Cause Analysis
We analyzed `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` and source code in `kernel/sched/cpufreq_schedutil.c:183`:
```c
static unsigned int sugov_next_freq_shared(struct sugov_cpu *sg_cpu, u64 time, unsigned long flags)
{
    ...
    if (flags & SCHED_CPUFREQ_RT_DL)
        return max_freq;
    ...
}
```
1. On Android 11 Treble GSIs, multiple essential background daemons (`wifi@1.1-service`, `wificond`, battery status polling, HAL timers) constantly schedule real-time tasks (`SCHED_FIFO` / `SCHED_RR`).
2. Every time an RT task fires, `sugov_next_freq_shared()` sets `max_freq` for the entire CPU cluster.
3. Because these timers fire every few milliseconds, both clusters were **permanently locked at 100% maximum clock**:
   - LITTLE cluster (cores 0-3): **1.71 GHz** (1709000 kHz)
   - BIG cluster (cores 4-7): **2.36 GHz** (2362000 kHz)
4. Furthermore, Huawei's proprietary PowerHAL communicates exclusively with `/sys/devices/system/cpu/cpufreq/policy0/interactive/boostpulse`, **and** reverse-engineering Huawei's closed-source `block/hisi_freq_ctl.S` revealed that `cpu_freq_request_add()` calls `sys_open`/`sys_write` directly from kernel space on `/sys/devices/system/cpu/cpu{0,4}/cpufreq/interactive/io_is_busy` during storage I/O bursts — neither exists under `schedutil`.

#### ✅ The Fix
1. Enforce `interactive` governor in `arch/arm64/configs/phenix_defconfig`:
   ```ini
   CONFIG_CPU_FREQ_DEFAULT_GOV_INTERACTIVE=y
   CONFIG_CPU_FREQ_GOV_INTERACTIVE=y
   ```
2. Update `/data/adb/service.d/01_zram_bbr.sh` to enforce `interactive` across all policies:
   ```bash
   echo interactive > /sys/devices/system/cpu/cpufreq/policy0/scaling_governor
   echo interactive > /sys/devices/system/cpu/cpufreq/policy4/scaling_governor
   ```
3. **Hardware Telemetry Verification:**
   - Cores immediately scale down to **480 MHz** (LITTLE) and **1402 MHz** (BIG) in idle.
   - Idle power draw slashed from 700+ mA down to **50–100 mA**.
   - Battery charging turned positive (**+379 mA**) over standard USB, allowing healthy charging while debugging.

---

### Incident 7: LCD Backlight Stay-Awake Drain

#### 🛑 The Error
Even after switching to `interactive`, battery charge climbed very slowly (+80 mA) when connected to PC USB.

#### 🔍 Root Cause Analysis
Checking global Android framework settings revealed:
```bash
adb shell settings get global stay_on_while_plugged_in
# Returned: 3 (BATTERY_PLUGGED_AC | BATTERY_PLUGGED_USB)
```
The LCD panel and Mali GPU were kept powered on indefinitely whenever a USB cable was plugged in, consuming an unnecessary 200–300 mA of current.

#### ✅ The Fix
Turn off stay-awake mode and turn off screen during background operations:
```bash
adb shell settings put global stay_on_while_plugged_in 0
adb shell input keyevent 26
```
Charging current jumped immediately to **`+379 mA`**.

---

### Incident 8: Huawei Blackbox Fault Monitor (BFM) 100% CPU Watchdog Spin

#### 🛑 The Error
Earlier kernel builds (`220926.img`) experienced sudden system freezes, high CPU spikes, and UI locks.

#### 🔍 Root Cause Analysis
In `drivers/hisi/mntn/blackbox/rdr_bootcheck.c`:
Huawei's Blackbox Fault Monitor executes a kernel thread `rdr_bootcheck_thread_body`. On EMUI stock ROMs, proprietary userland daemons signal boot milestones. On clean AOSP Treble GSIs, these daemons do not exist. The watchdog loop spun continuously checking uninitialized flags, consuming 100% of a CPU core and writing error dumps to `/dev/block/.../bootfail_info`, degrading eMMC flash storage.

#### ✅ The Fix
1. Neutralized the thread body in source code.
2. Stripped all BFM/BFMR options in `phenix_defconfig`:
   ```ini
   # CONFIG_HUAWEI_BFM is not set
   # CONFIG_HW_BFMR_HISI is not set
   # CONFIG_USE_BOOTFAIL_RECOVERY_SOLUTION is not set
   ```
Restored 0% idle CPU utilization and eliminated unnecessary flash wear.

---

### Incident 9: Wi-Fi Wakelock Printk Console Storm

#### 🛑 The Error
The device failed to enter deep sleep (suspend to RAM) over night, with `dmesg` flooded with connectivity prints.

#### 🔍 Root Cause Analysis
In `drivers/connectivity/hisi/platform/pm/plat_pm_wlan.c`, Huawei left verbose debugging printk statements active:
```c
OAL_IO_PRINT("wifi wakeup cmd send,wakelock cnt %lu\n", ...);
OAL_IO_PRINT("wifi sleep cmd send ,wakelock cnt %lu\n", ...);
```
Every ambient network broadcast or beacon frame triggered the Wi-Fi chip to wake the kernel, hold an internal wakelock, and dump text to the kernel ring buffer. Over **140 wakeups occurred in just 3 minutes**.

#### ✅ The Fix
Commented out lines 752, 1174, and 1442 in `plat_pm_wlan.c`. Wi-Fi chip now processes background beacons silently without waking the CPU core or logging to `dmesg`.

---

### Incident 10: Huawei OASES Dynamic Kernel Patching Conflict

#### 🛑 The Error
Random kernel deadlocks and hard crashes when running root applications.

#### 🔍 Root Cause Analysis
Stock Huawei kernels include **OASES** (Open Adaptive Security Engine by Baidu/Huawei, `CONFIG_OASES=y`). OASES places static PLTs (Procedure Linkage Tables) in the kernel text and dynamically hooks system calls.
When KernelSU was installed, both frameworks concurrently attempted to hook syscall dispatch paths (`sys_call_table` and LSM pointers), causing fatal race conditions and kernel panics.

#### ✅ The Fix
Completely removed OASES from the kernel configuration:
```ini
# CONFIG_OASES is not set
# CONFIG_OASES_SIGNATURE_SUPPORT is not set
# CONFIG_OASES_STATIC_PLTS is not set
```

---

### Incident 11: Treble GSI Superuser Routing (`/system/xbin/su` vs `/system/bin/su`)

#### 🛑 The Error
Apps requesting root access on Phhusson-based Treble GSIs reported *"Device not rooted"* or *"Binary not found"*, despite KernelSU reporting `Working`.

#### 🔍 Root Cause Analysis
* Phhusson Treble GSIs look for the superuser binary at **`/system/xbin/su`**.
* KernelSU's `sucompat` layer hooks **`/system/bin/su`**.
In `drivers/kernelsu/feature/sucompat.c`, KernelSU routes su invocations directly to `/system/bin/sh` with root credentials (`escape_with_root_profile`). Because `/system/xbin/su` was missing or pointed to a dummy stub, third-party apps never triggered the KernelSU hook.

#### ✅ The Fix
Create a symlink bridging the paths across any GSI:
```bash
mount -o remount,rw /
ln -sf /system/bin/sh /system/bin/su
```

---

### Incident 12: The Premature Cloud Push Trap (Axiom 21: The Live-Test Mandate)

#### 🛑 The Error
Pushing untested kernel commits or defconfig changes directly to GitHub, relying on GitHub Actions CI/CD to validate changes.

#### 🔍 Root Cause Analysis
A successful compile on a cloud runner is **not** validation:
* A kernel can compile with 0 errors but fail to boot on physical silicon due to hardware timings.
* A governor configuration (`schedutil`) compiles cleanly but drains the battery in real life due to live real-time daemon wakeups.
* Memory pool bugs (`pmalloc`) only manifest when the hardware MMU executes live `execve` calls.

#### ✅ The Fix: Axiom 21 Codified
The **Dual-Track Build Mandate** is now an invariant engineering law:
1. **Track 1 (Local In-Place Verification):** Compile locally (e.g. in WSL2). Flash directly to connected physical hardware via Fastboot (`fastboot flash kernel`). Verify:
   - Clean boot completion (`sys.boot_completed = 1`).
   - CPU idle frequencies (480 MHz / 1402 MHz).
   - KernelSU Manager status (`Working` with UAPI 5).
   - SusFS `prctl` response.
2. **Track 2 (Cloud Release):** Only after multi-vector live tests pass on the real device, commit and push to GitHub (`origin/main`). GitHub Actions CI then builds release packages and AnyKernel3 flashable zips with reproducible integrity.

---

### Incident 13: The WireGuard `zx2c4` Connection Reset Build Trap

#### 🛑 The Error
Running `./build.sh` locally on a clean tree failed during `make O=out phenix_defconfig`:
```text
curl: (35) Recv failure: Connection reset by peer
net/Kconfig:86: can't open file "net/wireguard/Kconfig"
```

#### 🔍 Root Cause Analysis
`scripts/fetch-latest-wireguard.sh` fetched `wireguard-linux-compat` exclusively from `git.zx2c4.com` with no mirror fallback. When `git.zx2c4.com` drops or resets TLS connections, `net/wireguard/Kconfig` is never created and Kconfig aborts immediately.

#### ✅ The Fix
Updated `scripts/fetch-latest-wireguard.sh` to automatically fall back to the official GitHub mirror (`https://github.com/WireGuard/wireguard-linux-compat/archive/refs/tags/v$VERSION.tar.gz`) whenever `git.zx2c4.com` fails.

---


---

### Incident 14: The Closed-Source `.S` `CONFIG_DEBUG_SPINLOCK` ABI Trap

#### The Error
Disabling `CONFIG_DEBUG_SPINLOCK` in `phenix_defconfig` to eliminate production spinlock overhead caused `vmlinux` link failures:
```text
drivers/huawei_platform/net/hw_netfilter/nf_ad_filter.c:459: undefined reference to `__raw_spin_lock_init'
block/hisi-blk-latency.c:426: undefined reference to `__raw_spin_lock_init'
block/hisi-blk-iosched-ufs-mq.c:1741: undefined reference to `__raw_spin_lock_init'
block/hisi_freq_ctl.c:421: more undefined references to `__raw_spin_lock_init' follow
```

#### Root Cause Analysis
Huawei ships several core vendor drivers as pre-assembled `.S` assembly files compiled against their original CI kernel config with `CONFIG_DEBUG_SPINLOCK=y`.
* `drivers/huawei_platform/net/hw_netfilter/*.S` can be safely removed by disabling `CONFIG_HW_NETFILTER_MODULE`.
* `block/hisi-blk-latency.S`, `block/hisi-blk-iosched-ufs-mq.S`, and `block/hisi_freq_ctl.S` are core block/storage drivers that directly call `__raw_spin_lock_init` and assume the `DEBUG_SPINLOCK` `spinlock_t` layout.

#### The Fix
1. Disabled `# CONFIG_HW_NETFILTER_MODULE is not set` (legacy EMUI ad/download filter bloat).
2. Kept `CONFIG_DEBUG_SPINLOCK=y` and enforced it as a non-negotiable invariant in `./build.sh --check-config`.
3. Silenced watchdog `printk` spam (`drivers/watchdog/hisi_sp805_wdt.c` `dev_info` -> `dev_dbg`, `kernel/huawei_init_watchdog.c` `pr_info` -> `pr_info_once`), cutting live `dmesg` watchdog noise from **312 lines to 1 line**.
4. Enabled native ARM64 eBPF JIT (`CONFIG_BPF_JIT=y`, `CONFIG_BPF_JIT_ALWAYS_ON=y`) and `CONFIG_CRYPTO_CHACHA20POLY1305=y`, verified live on device (`bpf_jit=1`).

---


---

### Incident 15: ZRAM `lz4hc` Decompression Failure (`err=-22`) & Empirical Storage/ZRAM Benchmarks

#### The Error
Benchmarking all compiled ZRAM compressors (`lz4`, `lz4hc`, `zstd`, `lzo`) on a scratch `zram1` device with a real 48 MB `/system/lib64/*.so` ELF corpus caused an immediate read failure on `lz4hc`:
```text
zram: Decompression failed! err=-22, page=227
Buffer I/O error on dev zram1, logical block 227, async page read
```

#### Root Cause Analysis
Although `lz4hc` is exposed in `/sys/block/zram0/comp_algorithm`, the Linux 4.9.337 `lz4hc` crypto/ZRAM backend returns `-EINVAL (-22)` when decompressing certain real binary pages. Enabling `lz4hc` on live Android swap would cause silent swap corruption and random process crashes.

#### Empirical A/B Results (`hi6250` `9WVDU18613005360`, 2026-12-19)
- **ZRAM (48 MB real ELF corpus):**
  - **`lz4`:** 66 MB/s write, 278 MB/s read, 1.92x ratio (`50.33 -> 26.16 MB`) — **verified default**.
  - **`zstd`:** 14 MB/s write, 113 MB/s read, 2.47x ratio (`50.33 -> 20.36 MB`) — 22% more RAM saved, 4.7x slower write.
  - **`lzo`:** 58 MB/s write, 274 MB/s read, 1.90x ratio — dominated by `lz4`.
  - **`lz4hc`:** **BROKEN on read (`err=-22`) — never use.**
- **eMMC I/O Scheduler (`mmcblk0`, cold cache):**
  - **`deadline`:** 161 MB/s seq write, 181 MB/s seq read, 98 MB/s 4K sync write (beats default `row` on all 3 tests).
  - **`noop`:** 156 MB/s seq write, **196 MB/s** seq read (+14.6% over `row`), 98 MB/s 4K sync write.
  - **`row` (default):** 159 MB/s seq write, 171 MB/s seq read, 95 MB/s 4K sync write.
  - **`zen`:** 161 MB/s seq write, 169 MB/s seq read, 96 MB/s 4K sync write.
  - **`cfq`:** 156 MB/s seq write, 171 MB/s seq read, 96 MB/s 4K sync write.

---

### Incident 16: Zero-Blob Elimination, Deep Debug Stripping & Flash-Era Code Audit (2026-12-27)

#### Breakthrough — Eliminating All 11 Prebuilt `.S` Block Blobs
Previously, Huawei's 11 pre-assembled `.S` block/bkops/freq_ctl blobs (`block/hisi-blk-*.S`, `block/hisi_freq_ctl.S`) forced `CONFIG_DEBUG_SPINLOCK=y` due to their hardcoded `spinlock_t` struct layout. By disabling `CONFIG_HISI_BLK`, `CONFIG_HISI_BK_OPS`, `CONFIG_HISI_MMC_MANUAL_BKOPS`, and `CONFIG_HISI_BLOCK_FREQUENCE_CONTROL` — and adding `#ifdef CONFIG_HISI_BLK` guards in 5 C files (`include/linux/blkdev.h`, `block/partition-generic.c`, `drivers/storage_rofa/storage_row/dm-row.c`, `fs/direct-io.c`, `fs/f2fs/data.c`) — the kernel compiles cleanly with **0 prebuilt `.S` blobs** and `CONFIG_DEBUG_SPINLOCK=n`.

- **Empirical A/B Verification (Live `9WVDU18613005360`, Zero-Blob `#6` + `deadline` + `512 KB` read-ahead):** **189 MB/s cold read / 173 MB/s fsync write** (beating the prior blob kernel's 184 MB/s R / 169 MB/s W).
- **Deep Config Modernization (`#9`, Hardware-Verified Live on `9WVDU18613005360`, 2026-12-27 — `215 MB/s` cold read / `167 MB/s` fsync write, `0` kernel/I/O/ZRAM errors, `selinux_hide` + `avc_spoof` `ret: 0` with `CONFIG_KALLSYMS_ALL=n`, `+289 mA` USB charge, `32.0°C`, Wi-Fi UP):** Stripped 16+ additional debug, server, and EMUI-only bloat flags (`CONFIG_SLUB_DEBUG`, `CONFIG_PM_DEBUG`, `CONFIG_PM_ADVANCED_DEBUG`, `CONFIG_PM_SLEEP_DEBUG`, `CONFIG_LIVEPATCH`, `CONFIG_KALLSYMS_ALL`, `CONFIG_TIMER_STATS`, `CONFIG_CMA_DEBUG`, `CONFIG_EXFAT_KERNEL_DEBUG`, `CONFIG_HISI_HWSPINLOCK_DEBUG`, `CONFIG_HISI_RPMB_TIME_DEBUG`, `CONFIG_SND_SOC_HICODEC_DEBUG`, `CONFIG_HUAWEI_SLEEPLOG`, `CONFIG_LOG_JANK`, `CONFIG_HUAWEI_STORAGE_ROFA`). Total kernel binary shrinkage vs baseline `#5`:
  - `Image`: `38,559,752` -> `36,775,944` bytes (**`-1.70 MB`**)
  - `Image.gz`: `14,085,478` -> `13,410,123` bytes (**`-660 KB`**)
- **Vendor-Hardwired Debug Symbols (Must Keep `=y`):** Confirmed via linker verification that `CONFIG_FSA9685_DEBUG_FS=y`, `CONFIG_HISI_COUL_TEST=y`, `CONFIG_HISI_REGULATOR_DEBUG=y`, `CONFIG_HISI_SR_DEBUG=y`, and `CONFIG_HISI_SR_DEBUG_SLEEP=y` are unconditionally referenced by Huawei vendor C drivers (`switch_fsa9685.c`, `hisi_coul_drv.c`, `drivers/hisi/pm/pm.c`).
- **Flash-Era C Prototype Audit:** Fixed 2 implicit-declaration/type-conflict bugs in `include/linux/susfs.h` and `drivers/kernelsu/feature/kernel_umount.c` (`susfs_run_try_umount_for_current_mnt_ns` and `susfs_try_umount_all`), verified 0 warnings without `-w`.
- **Alternative Root Variant Tested:** Verified **SukiSU Nova v3.0.0** (`5a3ec4145059`, `com.sukisu.nova`, `Manual Hook`) booting cleanly on `9WVDU18613005360` atop the zero-blob tree (auto-detected all 3 modules: `hybrid_mount`, `rezygisk`, `magisk-tailscaled`; SusFS disabled). Mainline branch remains **KernelSU-Next v3.4.2 + SusFS v1.5.5**.

---

## 📊 Summary of Hardware Lessons Learned

1. **Kirin is not Qualcomm:** Never treat Kirin 659 like generic GKI or Snapdragon. Fastboot flashes to `kernel`, memory uses `pmalloc`, and PowerHAL demands `interactive`.
2. **Zero Guessing:** Verify every parameter via hardware sysfs telemetry (`/sys/class/power_supply/`, `/sys/devices/system/cpu/`) rather than speculative assumption.
3. **Engine-First Philosophy:** Deliver a pure, robust, ultra-stable kernel engine. Leave userspace customizations, banking app bypasses, and module management to the userland KernelSU ecosystem.

---

## 👤 Credits & Authorship

Created by Antigravity & Q.S@RDOR.  
Licensed under the **GNU General Public License v2 (GPL-2.0)**.

# HiSilicon Kirin 659 (Hi6250) KernelSU v3.3.0

Custom Linux 4.9.337 kernel for HiSilicon Kirin 659 / Hi6250 devices with **in-tree KernelSU v3.3.0+** support, fixed SELinux structures, and zero-headache build automation.

---

## 📱 Device Compatibility

Tested and confirmed working on **Huawei P20 Lite (`ANE-L21`)**. Compatible with all Hi6250 platforms running EMUI 8 / EMUI 9 / Treble GSIs (Android 8.0 through Android 14+ GSIs):

| Model Codename | Marketing Name | Platform / SoC |
| :--- | :--- | :--- |
| **`Anne` / `ANE-xxx`** | Huawei P20 Lite / Nova 3e | Kirin 659 (Hi6250) |
| **`Leland` / `LLD-xxx`** | Honor 9 Lite | Kirin 659 (Hi6250) |
| **`Rhone` / `RNE-xxx`** | Huawei Mate 10 Lite / Nova 2i | Kirin 659 (Hi6250) |
| **`Bond` / `BND-xxx`** | Honor 7X | Kirin 659 (Hi6250) |
| **`Prague` / `PRA-xxx`** | Huawei P8 Lite 2017 / Honor 8 Lite | Kirin 655 (Hi6250) |
| **`Warsaw` / `WAS-xxx`** | Huawei P10 Lite | Kirin 658 (Hi6250) |

---

## ✨ Key Enhancements & Fixes in This Fork

1. **Vendored In-Tree KernelSU v3.3.0+ (`drivers/kernelsu`):**
   * KernelSU is committed directly into the kernel source.
   * Zero external `git clone` or fragile setup scripts needed during compilation.
   * Compatible with KernelSU Manager v3.3.0+ (UAPI v4, Legacy Mode).

2. **Huawei EMUI SELinux Fixes:**
   * Patched `type_attr_map_array` $\rightarrow$ `type_attr_map` for Linux 4.4/4.9 SELinux internals.
   * Patched Huawei's custom `ebitmap_init` signature requiring two parameters: `ebitmap_init(&db..., 0)`.

3. **Linker & VFS Hook Cleanups:**
   * Removed conflicting, obsolete VFS hook stubs in `fs/read_write.c`, `fs/exec.c`, `drivers/input/input.c`, and `security/selinux/hooks.c` that caused `undefined reference` errors with legacy syscall hooking.

4. **Kirin Defconfig Hardening:**
   * Force-enabled `CONFIG_KPROBES=y` and `CONFIG_KSU=y` in `phenix_defconfig` to prevent silent config pruning during `make olddefconfig`.

5. **Toolchain Modernization:**
   * Pinned and automated to use the official **ARM GCC 8.3** (`aarch64-linux-gnu-`) toolchain, bypassing dead Linaro 2019 URLs and avoiding GCC 14+ warning fatal halts (`KCFLAGS="-w"`).

---

## ⚡ Quick Start: 1-Click Local Build

You do not need to manually configure toolchains or environment variables.

### Prerequisites (Ubuntu / Debian / Kali / WSL2):
```bash
sudo apt-get update
sudo apt-get install -y bc bison build-essential curl flex git libelf-dev libssl-dev python3 xz-utils
```

### Build Command:
```bash
git clone https://github.com/qsardor/android_kernel_huawei_hi6250.git
cd android_kernel_huawei_hi6250
chmod +x build.sh
./build.sh
```

The script will:
* Automatically download the ARM GCC 8.3 toolchain (if not already installed).
* Compile the kernel using all available CPU cores.
* Package the images with Kirin 659 memory offsets into `out_images/`:
  * `Phenix_KSU-permissive-<date>.img`
  * `Phenix_KSU-enforcing-<date>.img`

---

## 🚀 Flashing to Device

> [!WARNING]
> **CRITICAL FOR HUAWEI KIRIN DEVICES:**
> Huawei Kirin uses a dedicated **`kernel`** partition for the Linux kernel and a separate partition for `ramdisk`.
> **DO NOT** run `fastboot flash boot`. You must flash strictly to the **`kernel`** partition!

### Windows (Automated):
Double-click `flash.bat` or run:
```cmd
flash.bat out_images\Phenix_KSU-permissive-*.img
```

### Linux / WSL / macOS:
```bash
chmod +x flash.sh
./flash.sh out_images/Phenix_KSU-permissive-*.img
```

### Manual Fastboot Command:
```bash
adb reboot bootloader
fastboot flash kernel out_images/Phenix_KSU-permissive-<date>.img
fastboot reboot
```

---

## 📱 Root Management Application

Once booted into Android, install the matching KernelSU Manager:
* **KernelSU Manager:** [KernelSU v3.3.0 Release](https://github.com/backslashxx/KernelSU/releases/tag/v3.3.0-43) (`KernelSU_v3.3.0-43_32644-release.apk`)

Upon launch, the app will report:
* **Status:** `Working` (Checkmark)
* **Mode:** `LEGACY`
* **Version:** `32646-4` (UAPI v4)

---

## 🛡️ Recovery & Rollback
If you ever need to rollback to your previous kernel:
1. Boot phone into Fastboot mode (Hold `Volume Down` and plug in USB cable).
2. Restore your backup:
   ```bash
   fastboot flash kernel stock_kernel_backup.img
   fastboot reboot
   ```

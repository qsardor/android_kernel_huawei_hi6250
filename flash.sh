#!/usr/bin/env bash
set -e

echo "========================================================"
echo " HiSilicon Kirin 659 (Hi6250) Kernel Flasher (Linux/WSL)"
echo "========================================================"

IMG_FILE="$1"
if [ -z "$IMG_FILE" ]; then
    IMG_FILE=$(ls -t out_images/Phenix_KSU-permissive-*.img 2>/dev/null | head -n 1)
    if [ -z "$IMG_FILE" ]; then
        IMG_FILE="Phenix_KSU_custom.img"
    fi
fi

if [ ! -f "$IMG_FILE" ]; then
    echo "[-] Error: No kernel image found or specified."
    echo "Usage: ./flash.sh path/to/kernel.img"
    exit 1
fi

echo "[*] Target Image: $IMG_FILE"

# Check device state
FB_DEV=$(fastboot devices 2>/dev/null | awk '{print $1}' | head -n 1)
if [ -z "$FB_DEV" ]; then
    echo "[!] Device not in Fastboot. Checking ADB..."
    ADB_DEV=$(adb devices | grep -E '\bdevice\b' | awk '{print $1}' | head -n 1)
    if [ -n "$ADB_DEV" ]; then
        echo "[*] Device found in ADB ($ADB_DEV). Rebooting to bootloader..."
        adb reboot bootloader
        sleep 5
    else
        echo "[-] Error: Device not found in ADB or Fastboot."
        echo "Please connect your device and enter Fastboot mode (Vol Down + USB)."
        exit 1
    fi
fi

echo ""
echo "[!] Flashing image strictly to the 'kernel' partition (NOT 'boot')..."
fastboot flash kernel "$IMG_FILE"

echo ""
echo "[+] Flashed successfully! Rebooting..."
fastboot reboot
echo "[+] Done."

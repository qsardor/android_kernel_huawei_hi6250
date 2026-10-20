#!/bin/bash
echo "===================================="
echo "Kernel Flasher (Phenix_KSU Hi6250)"
echo "===================================="
echo "Make sure your device is connected in fastboot/bootloader mode."
read -p "Press Enter to continue..."
echo "Flashing permissive kernel to kernel partition..."
for f in Phenix_KSU-permissive-*.img; do
    echo "Flashing: $f"
    fastboot flash kernel "$f"
done
echo "Rebooting..."
fastboot reboot
echo "Done."

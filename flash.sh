#!/bin/bash
echo "===================================="
echo "Kernel Flasher (Phenix_KSU)"
echo "===================================="
echo "Make sure your device is connected in fastboot/bootloader mode."
read -p "Press Enter to continue..."
echo "Flashing enforcing kernel by default..."
for f in Phenix_KSU-enforcing-*.img; do
    fastboot flash boot "$f"
done
echo "Rebooting..."
fastboot reboot
echo "Done."

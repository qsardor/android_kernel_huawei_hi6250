@echo off
echo ====================================
echo Kernel Flasher (Phenix_KSU)
echo ====================================
echo Make sure your device is connected in fastboot/bootloader mode.
pause
echo Flashing enforcing kernel by default...
for %%f in (Phenix_KSU-enforcing-*.img) do (
    fastboot flash boot "%%f"
)
echo Rebooting...
fastboot reboot
echo Done.
pause

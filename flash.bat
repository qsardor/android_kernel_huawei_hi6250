@echo off
setlocal enabledelayedexpansion

echo ========================================================
echo  HiSilicon Kirin 659 (Hi6250) Kernel Flasher (Windows)
echo ========================================================

:: Check for image file argument
set "IMG_FILE=%~1"
if "%IMG_FILE%"=="" (
    if exist "out_images\Phenix_KSU-permissive-*.img" (
        for /f "delims=" %%f in ('dir /b /o-d out_images\Phenix_KSU-permissive-*.img') do (
            set "IMG_FILE=out_images\%%f"
            goto :found_img
        )
    )
    if exist "Phenix_KSU_custom.img" (
        set "IMG_FILE=Phenix_KSU_custom.img"
        goto :found_img
    )
)

:found_img
if "%IMG_FILE%"=="" (
    echo [-] Error: No kernel image specified or found in out_images\
    echo Usage: flash.bat path\to\kernel.img
    pause
    exit /b 1
)

echo [*] Target Image: %IMG_FILE%

:: Check fastboot devices
echo [*] Checking Fastboot connection...
for /f "tokens=1" %%d in ('fastboot devices 2^>nul') do set "DEVICE_FB=%%d"

if "%DEVICE_FB%"=="" (
    echo [!] No Fastboot device detected. Checking ADB...
    for /f "tokens=1" %%d in ('adb devices ^| findstr /r /c:"[0-9a-zA-Z].*device"') do set "DEVICE_ADB=%%d"
    if not "%DEVICE_ADB%"=="" (
        echo [*] Device detected in ADB (%DEVICE_ADB%). Rebooting to Bootloader...
        adb reboot bootloader
        timeout /t 5 /nobreak >nul
    ) else (
        echo [-] Error: Device not found in ADB or Fastboot.
        echo Please connect your phone and boot to Fastboot (Hold Vol Down + Plug USB).
        pause
        exit /b 1
    )
)

echo.
echo [!] CRITICAL WARNING FOR KIRIN:
echo Flashing strictly to the 'kernel' partition (NOT 'boot').
echo.
fastboot flash kernel "%IMG_FILE%"
if %errorlevel% neq 0 (
    echo [-] Flashing failed! Check cable connection and unlocked bootloader status.
    pause
    exit /b %errorlevel%
)

echo.
echo [+] Flashed successfully! Rebooting phone...
fastboot reboot
echo [+] Done! Enjoy KernelSU.
pause

#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

TOOLCHAIN_DIR="$SCRIPT_DIR/toolchain"
TOOLCHAIN_NAME="gcc-arm-8.3-2019.03-x86_64-aarch64-linux-gnu"
TOOLCHAIN_TAR="${TOOLCHAIN_NAME}.tar.xz"
TOOLCHAIN_URL="https://developer.arm.com/-/media/Files/downloads/gnu-a/8.3-2019.03/binrel/${TOOLCHAIN_TAR}"
OUT_DIR="$SCRIPT_DIR/out"
OUT_IMAGES_DIR="$SCRIPT_DIR/out_images"

echo "========================================================"
echo " HiSilicon Kirin 659 (Hi6250) KernelSU Automated Builder"
echo "========================================================"

# 1. Ensure Toolchain
if [ ! -d "$TOOLCHAIN_DIR/$TOOLCHAIN_NAME" ]; then
    echo "[*] Toolchain not found. Downloading ARM GCC 8.3..."
    mkdir -p "$TOOLCHAIN_DIR"
    wget -c --show-progress "$TOOLCHAIN_URL" -O "$TOOLCHAIN_DIR/$TOOLCHAIN_TAR"
    echo "[*] Extracting toolchain..."
    tar xf "$TOOLCHAIN_DIR/$TOOLCHAIN_TAR" -C "$TOOLCHAIN_DIR"
    rm -f "$TOOLCHAIN_DIR/$TOOLCHAIN_TAR"
fi

export PATH="$TOOLCHAIN_DIR/$TOOLCHAIN_NAME/bin:$PATH"

echo "[*] Using Compiler: $(aarch64-linux-gnu-gcc --version | head -n 1)"

# 2. Build Configuration
export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
CORES=$(nproc --all 2>/dev/null || nproc 2>/dev/null || echo 4)

echo "[*] Configuring kernel with phenix_defconfig..."
make O=out phenix_defconfig

# 3. Compile Kernel
echo "[*] Compiling Linux 4.9 kernel using $CORES cores..."
make O=out -j"$CORES"

if [ ! -f "out/arch/arm64/boot/Image.gz" ]; then
    echo "[-] Error: Kernel Image.gz not found. Compilation failed."
    exit 1
fi

# 4. Assemble Boot Images
mkdir -p "$OUT_IMAGES_DIR"
DATE_TAG=$(date +%d%m%y)

KIRIN_OFFSETS="--base 0x00478000 --kernel_offset 0x00008000 --ramdisk_offset 0x0ff88000 --second_offset 0x00e88000 --tags_offset 0x07988000 --header_version 0"
CMDLINE_COMMON="loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 buildvariant=user"

echo "[*] Packing Permissive Boot Image..."
tools/mkbootimg --kernel out/arch/arm64/boot/Image.gz \
  $KIRIN_OFFSETS \
  --cmdline "$CMDLINE_COMMON androidboot.selinux=permissive" \
  --output "$OUT_IMAGES_DIR/Phenix_KSU-permissive-${DATE_TAG}.img"

echo "[*] Packing Enforcing Boot Image..."
tools/mkbootimg --kernel out/arch/arm64/boot/Image.gz \
  $KIRIN_OFFSETS \
  --cmdline "$CMDLINE_COMMON androidboot.selinux=enforcing" \
  --output "$OUT_IMAGES_DIR/Phenix_KSU-enforcing-${DATE_TAG}.img"

echo "========================================================"
echo "[+] Build Successful!"
echo "Flashable images saved to: $OUT_IMAGES_DIR/"
ls -lh "$OUT_IMAGES_DIR"/Phenix_KSU-*.img
echo "========================================================"

# --- PACKAGING ---
echo "[*] Downloading KernelSU-Next APK..."
wget -q --show-progress "https://github.com/KernelSU-Next/KernelSU-Next/releases/download/v3.4.2/KernelSU_Next_v3.4.2_33355-release.apk" -O "$OUT_IMAGES_DIR/KernelSU_Next_v3.4.2.apk"

echo "[*] Creating Release.zip..."
cp "$SCRIPT_DIR/flash.bat" "$OUT_IMAGES_DIR/"
cp "$SCRIPT_DIR/flash.sh" "$OUT_IMAGES_DIR/"
cd "$OUT_IMAGES_DIR"
zip -q Release.zip Phenix_KSU-*-${DATE_TAG}.img KernelSU_Next_v3.4.2.apk flash.bat flash.sh
echo "[+] Release.zip generated in $OUT_IMAGES_DIR/"

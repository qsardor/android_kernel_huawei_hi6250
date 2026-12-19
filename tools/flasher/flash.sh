#!/usr/bin/env bash
# ==============================================================================
# Fastboot Kernel Flasher for HiSilicon Kirin 659 (Hi6250)
# Strictly targets `kernel` partition (NEVER `boot`).
# ==============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

VARIANT="permissive"
EXPLICIT_IMG=""
AUTO_YES=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --enforcing)  VARIANT="enforcing" ;;
        --permissive) VARIANT="permissive" ;;
        -y|--yes)     AUTO_YES=1 ;;
        -h|--help)
            echo "Usage: ./flash.sh [--permissive|--enforcing] [-y|--yes] [image.img]"
            exit 0
            ;;
        *) EXPLICIT_IMG="$1" ;;
    esac
    shift
done

echo -e "${BLUE}====================================================${NC}"
echo -e "${BLUE} HiSilicon Kirin 659 Fastboot Kernel Flasher        ${NC}"
echo -e "${BLUE}====================================================${NC}"

if ! command -v fastboot >/dev/null 2>&1; then
    echo -e "${RED}[!] Error: 'fastboot' command not found in PATH.${NC}"
    exit 1
fi

echo -e "${YELLOW}[*] Scanning for device in Fastboot Mode...${NC}"
DEVICE=$(fastboot devices | awk 'NF>=2 {print $1; exit}')
if [ -z "$DEVICE" ]; then
    echo -e "${RED}[!] No fastboot device detected.${NC}"
    echo "    1. Power off phone completely."
    echo "    2. Hold Volume Down and plug USB cable into PC."
    echo "    3. Wait for white FASTBOOT & RESCUE MODE screen."
    exit 1
fi
echo -e "${GREEN}[+] Detected Device Serial: ${DEVICE}${NC}"

if [ -n "$EXPLICIT_IMG" ]; then
    TARGET_IMG="$EXPLICIT_IMG"
else
    TARGET_IMG=$(ls -1t "Phenix_KSU-${VARIANT}-"*.img 2>/dev/null | head -n 1 || true)
    if [ -z "$TARGET_IMG" ]; then
        TARGET_IMG=$(ls -1t "../../out_images/Phenix_KSU-${VARIANT}-"*.img 2>/dev/null | head -n 1 || true)
    fi
fi

if [ -z "$TARGET_IMG" ] || [ ! -f "$TARGET_IMG" ]; then
    echo -e "${RED}[!] Error: No Phenix_KSU-${VARIANT}-*.img found to flash.${NC}"
    exit 1
fi

IMG_DIR="$(dirname "$TARGET_IMG")"
IMG_BASE="$(basename "$TARGET_IMG")"
if [ -f "${IMG_DIR}/SHA256SUMS.txt" ] && grep -q " ${IMG_BASE}$" "${IMG_DIR}/SHA256SUMS.txt"; then
    echo -e "${BLUE}[*] Verifying SHA256 checksum...${NC}"
    (cd "$IMG_DIR" && grep " ${IMG_BASE}$" SHA256SUMS.txt | sha256sum -c -)
fi

echo -e "${BLUE}[*] Target Image:${NC} $TARGET_IMG"
echo -e "${YELLOW}[!] Target Partition:${NC} kernel (NEVER boot on Kirin 659)"

if [ "$AUTO_YES" -eq 0 ]; then
    read -rp "Proceed with flashing? (y/N): " CONFIRM
    if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
        echo "Flashing aborted."
        exit 0
    fi
fi

echo -e "${YELLOW}[*] Flashing kernel partition...${NC}"
fastboot flash kernel "$TARGET_IMG"
echo -e "${GREEN}[+] Kernel flashed successfully!${NC}"

if [ "$AUTO_YES" -eq 0 ]; then
    read -rp "Reboot device now? (Y/n): " REBOOT_CONFIRM
    if [[ ! "$REBOOT_CONFIRM" =~ ^[Nn]$ ]]; then
        fastboot reboot
    fi
else
    fastboot reboot
fi
echo -e "${GREEN}[+] Done!${NC}"

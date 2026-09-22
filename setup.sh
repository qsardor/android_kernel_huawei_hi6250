#!/bin/sh
set -eu

GKI_ROOT=$(pwd)

echo "[+] Setting up KernelSU-Next (Legacy Branch) for Kirin 659"

# 1. Pull KernelSU-Next Legacy
rm -rf KernelSU-Next drivers/kernelsu
curl -sSL https://raw.githubusercontent.com/KernelSU-Next/KernelSU-Next/legacy/kernel/setup.sh | bash -s legacy

# 2. Apply C Header Patches for Linux 4.9
echo "[+] Patching KernelSU-Next headers for Linux 4.9 compatibility..."
sed -i 's|<linux/compiler_types.h>|<linux/compiler.h>|g' KernelSU-Next/kernel/sulog/event.h KernelSU-Next/kernel/feature/sucompat.c
sed -i 's|<linux/sched/signal.h>|<linux/sched.h>|g' KernelSU-Next/kernel/hook/setuid_hook.c

# 3. Patch KSU Kconfig default to avoid kprobes overriding manual hooks
echo "[+] Disabling default kprobes in Kconfig..."
sed -i 's/default y/default n/' KernelSU-Next/kernel/Kconfig

echo "[+] Setup complete."

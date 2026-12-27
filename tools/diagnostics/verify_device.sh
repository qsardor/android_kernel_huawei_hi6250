#!/usr/bin/env bash
# ==============================================================================
# HiSilicon Kirin 659 (Hi6250) Live Hardware & Kernel Verification Harness
# ==============================================================================
set -euo pipefail
export MSYS_NO_PATHCONV=1

if ! command -v adb >/dev/null 2>&1; then
    echo "[-] ERROR: adb not found in PATH" >&2
    exit 1
fi

SERIAL=$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')
if [ -z "${SERIAL}" ]; then
    echo "[-] ERROR: No ADB device connected" >&2
    exit 1
fi

adb_get() { adb shell "$1" 2>/dev/null | tr -d '\r'; }

echo "[*] Target Device  : ${SERIAL}"
BOOT_DONE=$(adb_get "getprop sys.boot_completed")
UNAME_OUT=$(adb_get "uname -a")
SELINUX=$(adb_get "getenforce")
GOV_L=$(adb_get "cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor")
GOV_B=$(adb_get "cat /sys/devices/system/cpu/cpufreq/policy4/scaling_governor")
FREQ_L=$(adb_get "cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
MAX_L=$(adb_get "cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq")
FREQ_B=$(adb_get "cat /sys/devices/system/cpu/cpu4/cpufreq/scaling_cur_freq")
MAX_B=$(adb_get "cat /sys/devices/system/cpu/cpu4/cpufreq/scaling_max_freq")
QDISC=$(adb_get "sysctl -n net.core.default_qdisc")
TCP_CC=$(adb_get "sysctl -n net.ipv4.tcp_congestion_control")
BPF_JIT=$(adb_get "cat /proc/sys/net/core/bpf_jit_enable 2>/dev/null || echo disabled")
ZRAM_ALG=$(adb_get "cat /sys/block/zram0/comp_algorithm")
ZRAM_ACTIVE=
IO_SCHED=unknown"
IO_SCHED=unknown"$(adb_get "grep -c '/dev/block/zram0' /proc/swaps || true")
CAP=$(adb_get "cat /sys/class/power_supply/Battery/capacity")
CUR=$(adb_get "cat /sys/class/power_supply/Battery/current_now")
TEMP_RAW=$(adb_get "cat /sys/class/power_supply/Battery/temp")
TEMP_C=$(awk "BEGIN {printf \"%.1f\", ${TEMP_RAW:-0}/10}")

ROOT_UID=$(adb_get "su -c 'id -u'")
KSUD_VER=$(adb_get "su -c '/data/adb/ksud -V 2>/dev/null || echo unknown'")
SUSFS_CFG=$(adb_get "su -c 'zcat /proc/config.gz 2>/dev/null | grep -c \"^CONFIG_KSU_SUSFS=y$\" || true'")

DMESG_BUF=$(adb shell "su -c dmesg" | tr -d '\r')
LEGACY_NOISE=$(printf '%s\n' "$DMESG_BUF" | grep -cE "bfm_process_upp|wifi (wakeup|sleep) cmd send|hw_kstate|hwlog_wq" || true)
WDT_NOISE=$(printf '%s\n' "$DMESG_BUF" | grep -cE "watchdog kick now|init_watchdog is not enabled" || true)

echo "[*] Boot Completed : ${BOOT_DONE}"
echo "[*] Kernel         : ${UNAME_OUT}"
echo "[*] SELinux        : ${SELINUX}"
echo "[*] Governors      : LITTLE=${GOV_L} (${FREQ_L}/${MAX_L} kHz) | BIG=${GOV_B} (${FREQ_B}/${MAX_B} kHz)"
echo "[*] Network        : qdisc=${QDISC} | tcp=${TCP_CC} | bpf_jit=${BPF_JIT}"
echo "[*] ZRAM           : active=${ZRAM_ACTIVE} | algos=${ZRAM_ALG}"
echo "    eMMC I/O       : "
echo "[*] Battery        : ${CAP}% (${CUR} mA, ${TEMP_C} C)"
echo "[*] KernelSU       : uid=${ROOT_UID} | ${KSUD_VER} | susfs_cfg=${SUSFS_CFG}"
echo "[*] dmesg Noise    : legacy=${LEGACY_NOISE} (exp 0) | watchdog=${WDT_NOISE}"

FAIL=0
[ "${BOOT_DONE}" = "1" ]          || { echo "[-] FAIL: boot not completed" >&2; FAIL=1; }
[ "${GOV_L}" = "interactive" ]    || { echo "[-] FAIL: LITTLE governor is ${GOV_L}" >&2; FAIL=1; }
[ "${GOV_B}" = "interactive" ]    || { echo "[-] FAIL: BIG governor is ${GOV_B}" >&2; FAIL=1; }
[ "${TCP_CC}" = "bbr" ]           || { echo "[-] FAIL: TCP CC is ${TCP_CC}" >&2; FAIL=1; }
[ "${QDISC}" = "fq" ]             || { echo "[-] FAIL: qdisc is ${QDISC}" >&2; FAIL=1; }
[ "${ZRAM_ACTIVE}" = "1" ]        || { echo "[-] FAIL: ZRAM swap not active" >&2; FAIL=1; }
[ "${ROOT_UID}" = "0" ]           || { echo "[-] FAIL: KernelSU root unavailable" >&2; FAIL=1; }
[ "${LEGACY_NOISE}" = "0" ]       || { echo "[-] FAIL: legacy telemetry/Wi-Fi dmesg spam (${LEGACY_NOISE})" >&2; FAIL=1; }

if [ "${WDT_NOISE}" -gt 2 ]; then
    echo "[!] WARN: watchdog printk spam detected (${WDT_NOISE} lines)" >&2
fi

if [ "${BPF_JIT}" = "disabled" ]; then
    echo "[!] WARN: CONFIG_BPF_JIT is disabled in running kernel" >&2
fi

if [ "$FAIL" -ne 0 ]; then
    echo "[-] VERIFICATION FAILED" >&2
    exit 1
fi

echo "[+] ALL REQUIRED HARDWARE & KERNEL CHECKS PASSED"

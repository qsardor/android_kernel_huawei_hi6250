#!/system/bin/sh
# Optional no-SIM battery optimization for hi6250 (ANE-LX1 / LeaOS Android 11 GSI):
# Unconditionally shuts down Balong RIL (eliminating Cell standby drain & *telephony-radio* wakelocks),
# disables Wi-Fi wakeup/BLE background scans, Bluetooth, and NFC while preserving Wi-Fi.
# NOTE: Only install to /data/adb/service.d/ on Wi-Fi-only / no-SIM devices!
(
  while [ "" != "1" ]; do sleep 2; done
  sleep 5
  settings put global airplane_mode_radios cell,wimax 2>/dev/null
  settings put global airplane_mode_on 1 2>/dev/null
  cmd connectivity airplane-mode enable 2>/dev/null
  stop vendor.ril-daemon 2>/dev/null
  stop ril-daemon 2>/dev/null
  svc wifi enable 2>/dev/null
  settings put global wifi_wakeup_enabled 0 2>/dev/null
  settings put global wifi_scan_always_enabled 0 2>/dev/null
  settings put global ble_scan_always_enabled 0 2>/dev/null
  settings put global bluetooth_on 0 2>/dev/null
  svc bluetooth disable 2>/dev/null
  svc nfc disable 2>/dev/null
) >/dev/null 2>&1 </dev/null &

#!/usr/bin/env bash
# adb reverse ile cihazdaki 8080 portunu bilgisayara bağlar.
source "$(dirname "$0")/lib.sh"
ADB="${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools/adb"
[[ -x "$ADB" ]] || { echo "HATA: adb bulunamadı: $ADB (Android SDK kurulu mu?)" >&2; exit 1; }

SERI="${1:-${ANDROID_SERIAL:-}}"
if [[ -z "$SERI" ]]; then
    mapfile -t CIHAZLAR < <("$ADB" devices | awk 'NR > 1 && $2 == "device" {print $1}')
    [[ ${#CIHAZLAR[@]} -eq 1 ]] || {
        echo "HATA: ${#CIHAZLAR[@]} cihaz bağlı; seri numarasını verin:" >&2; "$ADB" devices >&2; exit 1; }
    SERI="${CIHAZLAR[0]}"
fi
"$ADB" -s "$SERI" reverse tcp:8080 tcp:8080 >/dev/null
bilgi "$SERI: cihazdaki 127.0.0.1:8080 bu bilgisayarın 8080 portuna yönlendirildi"

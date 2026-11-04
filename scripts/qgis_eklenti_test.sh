#!/usr/bin/env bash
# QGIS eklentisini arayüzsüz çalıştırıp test eder.
source "$(dirname "$0")/lib.sh"
db_calisiyor_mu

GECICI="$(mktemp -d)"
trap 'rm -rf "$GECICI/.config" "$GECICI/.local" "$GECICI/.cache"' EXIT
CIKTI="${1:-$GECICI/cikti}"
mkdir -p "$CIKTI"
HOME="$GECICI" XDG_CONFIG_HOME="$GECICI/.config" XDG_DATA_HOME="$GECICI/.local/share" \
QT_QPA_PLATFORM=offscreen \
    python3 -X faulthandler "$KOK/qgis-plugin/test/eklenti_test.py" "$KOK/qgis-plugin" "$CIKTI" 2>&1 \
    | grep -v "QStandardPaths\|propagateSizeHints"
bilgi "Panel görüntüleri: $CIKTI"

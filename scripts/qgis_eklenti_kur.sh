#!/usr/bin/env bash
# QGIS eklentisini aktif profile sembolik bağla bağlar.
source "$(dirname "$0")/lib.sh"

PROFIL="${QGIS_PROFIL:-$HOME/.local/share/QGIS/QGIS4/profiles/default}"
if [[ ! -d "$PROFIL" ]]; then
    echo "HATA: QGIS profili bulunamadı: $PROFIL (QGIS'i bir kez açıp kapatın ya da QGIS_PROFIL verin)" >&2
    exit 1
fi
mkdir -p "$PROFIL/python/plugins"
ln -sfn "$KOK/qgis-plugin/akilli_market" "$PROFIL/python/plugins/akilli_market"
bilgi "Bağlandı: $PROFIL/python/plugins/akilli_market -> $KOK/qgis-plugin/akilli_market"

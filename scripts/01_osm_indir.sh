#!/usr/bin/env bash
# Kaynak OSM dosyasını indirir ve MD5 ile doğrular.
source "$(dirname "$0")/lib.sh"
gerekli curl md5sum

mkdir -p "$VERI"
cd "$VERI"
dosya="$(basename "$OSM_KAYNAK")"

bilgi "MD5 alınıyor: $OSM_KAYNAK_URL.md5"
curl -fsSL "$OSM_KAYNAK_URL.md5" -o "$dosya.md5"

if [[ -f "$dosya" ]] && md5sum -c --status "$dosya.md5"; then
    bilgi "$dosya güncel, indirme atlandı"
    exit 0
fi

bilgi "İndiriliyor: $dosya"
curl -fL --retry 3 -o "$dosya.part" "$OSM_KAYNAK_URL"
mv "$dosya.part" "$dosya"

md5sum -c "$dosya.md5"
bilgi "Tamam: $OSM_KAYNAK"

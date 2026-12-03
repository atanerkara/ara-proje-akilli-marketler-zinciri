#!/usr/bin/env bash
# TÜİK mahalle nüfusunu yükler ve OSM mahalleleriyle eşleştirir. Önce 03_osm_yukle.sh ve 05_market.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

csv="$VERI/$TUIK_NUFUS_CSV"
[[ -f "$csv" ]] || { echo "HATA: $csv yok. TÜİK'ten indirme adımları: README.md > Veri bölümü" >&2; exit 1; }
elle="$KOK/config/nufus_eslesme_elle.csv"
[[ -f "$elle" ]] || { echo "HATA: $elle yok (boş olabilir ama başlık satırı olmalı)" >&2; exit 1; }

bilgi "TÜİK nüfusu yükleniyor ve eşleştiriliyor: $TUIK_NUFUS_CSV"
psql_db -v dosya="/data/$TUIK_NUFUS_CSV" -f /sql/30_nufus.sql < "$elle"

bilgi "Kontroller"
psql_db -f /sql/31_nufus_kontrol.sql
bilgi "Tamam"

#!/usr/bin/env bash
# Zincir şubelerini yükler (isteğe bağlı). Önce 05 ve 06 çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

DOSYA="$VERI/$ZINCIR_CSV"
[[ -f "$DOSYA" ]] || { echo "HATA: $DOSYA yok (README.md > İsteğe bağlı veriler)" >&2; exit 1; }

bilgi "Zincir şubeleri: $DOSYA"
psql_db -v dosya="/data/$ZINCIR_CSV" -f /sql/24_zincir.sql
psql_db -c "SELECT zincir, konum, count(*) AS sube, count(osm_market_id) AS osm_ile_eslesen
            FROM zincir.market GROUP BY 1, 2 ORDER BY 1, 2"
bilgi "Tamam"

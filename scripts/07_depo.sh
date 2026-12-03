#!/usr/bin/env bash
# Gerçek ve ideal depoyu hesaplar. Önce 05_market.sh ve 06_nufus.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

if [[ -n "${GERCEK_DEPO_LON:-}" ]]; then
    bilgi "Gerçek depo parametreleri: $GERCEK_DEPO_AD"
    psql_db <<SQL
INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('gercek_depo_ad',  '$GERCEK_DEPO_AD',  'Gerçek depo adı (config/bolge.env)'),
    ('gercek_depo_lon', '$GERCEK_DEPO_LON', 'Gerçek depo boylamı (yaklaşık)'),
    ('gercek_depo_lat', '$GERCEK_DEPO_LAT', 'Gerçek depo enlemi (yaklaşık)')
ON CONFLICT (anahtar) DO UPDATE SET deger = EXCLUDED.deger;
SQL
else
    bilgi "Gerçek depo tanımlı değil, sadece ideal depo hesaplanacak"
    psql_db -c "DELETE FROM public.parametre WHERE anahtar LIKE 'gercek_depo_%'"
fi

bilgi "Depolar kuruluyor (ideal depo hesabı)"
psql_db -f /sql/40_depo.sql

bilgi "Kontroller"
psql_db -f /sql/41_depo_kontrol.sql
bilgi "Tamam"

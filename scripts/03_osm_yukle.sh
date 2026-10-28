#!/usr/bin/env bash
# Bölgenin OSM verisini PostGIS'e yükler. Önce 02_bolge_kes.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli osm2pgsql docker
db_calisiyor_mu
[[ -f "$BOLGE_PBF" ]] || { echo "HATA: $BOLGE_PBF yok, önce 02_bolge_kes.sh" >&2; exit 1; }

bilgi "Şemalar ve parametre tablosu"
psql_db -f /sql/00_semalar.sql
psql_db -f /sql/01_parametre.sql

bilgi "Bölge parametreleri yazılıyor ($BOLGE_ADI)"
psql_db <<SQL
INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('bolge_adi',          '$BOLGE_ADI',          'Pilot bölge adı (config/bolge.env)'),
    ('bolge_osm_relation', '$BOLGE_OSM_RELATION', 'İlçe sınırının OSM relation kimliği'),
    ('bolge_tampon_m',     '$BOLGE_TAMPON_M',     'Kenar etkisi tamponu (m)'),
    ('bolge_srid',         '$BOLGE_SRID',         'Mesafe/alan hesapları için metrik SRID')
ON CONFLICT (anahtar) DO UPDATE SET deger = EXCLUDED.deger, aciklama = EXCLUDED.aciklama;
SQL

bilgi "osm2pgsql ile yükleniyor: $BOLGE_PBF"
PGPASSWORD="$POSTGRES_PASSWORD" osm2pgsql --create --output=flex \
    --style="$KOK/scripts/osm_flex.lua" \
    --host=localhost --port="$POSTGRES_PORT" \
    --username="$POSTGRES_USER" --database="$POSTGRES_DB" \
    "$BOLGE_PBF"

bilgi "Bölge sınırı ve tampon"
psql_db -f /sql/02_bolge.sql

bilgi "Özet"
psql_db -P footer=off <<'SQL'
SELECT 'osm.yol'    AS tablo, count(*) AS satir FROM osm.yol
UNION ALL SELECT 'osm.market', count(*) FROM osm.market
UNION ALL SELECT 'osm.sinir (ilçe)',    count(*) FROM osm.sinir WHERE admin_level = 6
UNION ALL SELECT 'osm.sinir (mahalle)', count(*) FROM osm.sinir WHERE admin_level = 8;
SELECT ad, round(alan_km2::numeric, 1) AS alan_km2 FROM public.bolge;
SQL
bilgi "Tamam"

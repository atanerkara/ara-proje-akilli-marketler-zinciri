#!/usr/bin/env bash
# Saha kontrol listesini CSV ve KML olarak yazar. Önce 08 çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli ogr2ogr docker
db_calisiyor_mu

CIKTI="$VERI/saha"
mkdir -p "$CIKTI"

bilgi "Kontrol listesi hesaplanıyor"
psql_db -f /sql/59_saha_kontrol.sql

csv() { psql_db -c "COPY ($1) TO STDOUT WITH (FORMAT csv, HEADER)" > "$2"; }

bilgi "CSV dosyaları: $CIKTI"
csv "SELECT * FROM saha.mahalle_ozet ORDER BY oncelik" "$CIKTI/mahalle_ozet.csv"
csv "SELECT o.oncelik, k.mahalle, k.kontrol, k.osm_id, k.overture_id, k.ad, k.marka, k.tur, k.kategori,
            round(k.overture_guven::numeric, 2) AS overture_guven,
            round(ST_Y(k.geom)::numeric, 6) AS lat, round(ST_X(k.geom)::numeric, 6) AS lon
     FROM saha.kontrol_nokta k LEFT JOIN saha.mahalle_ozet o USING (mahalle)
     ORDER BY o.oncelik, k.kontrol, k.ad" "$CIKTI/kontrol_nokta.csv"
csv "SELECT a.alan_id, o.oncelik, a.mahalle, a.nufus, round(a.alan_km2::numeric, 3) AS alan_km2,
            round(ST_Y(ST_PointOnSurface(a.geom))::numeric, 6) AS lat,
            round(ST_X(ST_PointOnSurface(a.geom))::numeric, 6) AS lon
     FROM saha.kontrol_alan a LEFT JOIN saha.mahalle_ozet o USING (mahalle)
     ORDER BY o.oncelik, a.nufus DESC" "$CIKTI/kontrol_alan.csv"

bilgi "KML: $CIKTI/saha_kontrol.kml"
PGPASSWORD="$POSTGRES_PASSWORD" ogr2ogr -f KML "$CIKTI/saha_kontrol.kml" \
    "PG:host=127.0.0.1 port=$POSTGRES_PORT dbname=$POSTGRES_DB user=$POSTGRES_USER" \
    -nln saha_kontrol -nlt GEOMETRY -sql "
    SELECT CASE k.kontrol WHEN 'overture_yeni' THEN '[YENI] ' WHEN 'yalniz_osm' THEN '[OSM?] '
                ELSE '[OSM] ' END || coalesce(k.ad, '?') AS \"Name\",
           concat_ws(' | ', k.kontrol, k.mahalle, k.osm_id, k.kategori,
                     'guven ' || round(k.overture_guven::numeric, 2)) AS \"Description\",
           k.geom::geometry AS geom
    FROM saha.kontrol_nokta k
    UNION ALL
    SELECT 'Marketsiz alan ' || a.alan_id, concat_ws(' | ', a.mahalle, a.nufus || ' kişi'),
           a.geom::geometry
    FROM saha.kontrol_alan a"

[[ -f "$CIKTI/saha_market.csv" ]] || echo "tarih,islem,osm_id,lat,lon,ad,marka,shop,not" > "$CIKTI/saha_market.csv"
[[ -f "$CIKTI/saha_alan.csv" ]]   || echo "tarih,mahalle,kapsam,not" > "$CIKTI/saha_alan.csv"

psql_db -c "SELECT kontrol, count(*) FROM saha.kontrol_nokta GROUP BY 1 ORDER BY 1"
psql_db -c "SELECT count(*) AS marketsiz_alan, sum(nufus) AS nufus FROM saha.kontrol_alan"
bilgi "Tamam"

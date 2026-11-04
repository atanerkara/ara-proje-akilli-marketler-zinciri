#!/usr/bin/env bash
# Overture Maps market verisini indirip yükler (isteğe bağlı). Önce 05 çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli ogr2ogr docker
db_calisiyor_mu

DOSYA="$VERI/overture_yer_${OVERTURE_SURUM}.parquet"
KAYNAK="/vsis3/overturemaps-us-west-2/release/${OVERTURE_SURUM}/theme=places/type=place"
ALANLAR="id,confidence,names.primary,brand.names.primary,brand.wikidata,basic_category,taxonomy.primary,taxonomy.hierarchy,operating_status,sources"

if [[ ! -f "$DOSYA" ]]; then
    read -r XMIN YMIN XMAX YMAX < <(psql_db -At -F' ' -c \
        "SELECT ST_XMin(e), ST_YMin(e), ST_XMax(e), ST_YMax(e) FROM (SELECT ST_Extent(tampon) e FROM public.bolge) x")
    bilgi "Overture $OVERTURE_SURUM indiriliyor: kutu $XMIN $YMIN $XMAX $YMAX"
    AWS_NO_SIGN_REQUEST=YES AWS_REGION=us-west-2 \
    ogr2ogr -f Parquet "$DOSYA.gecici" "PARQUET:$KAYNAK" \
        -spat "$XMIN" "$YMIN" "$XMAX" "$YMAX" -select "$ALANLAR" -nln yer -progress
    mv "$DOSYA.gecici" "$DOSYA"
else
    bilgi "Zaten indirilmiş: $DOSYA"
fi

bilgi "Veri tabanına yükleniyor: overture.yer"
psql_db -c "CREATE SCHEMA IF NOT EXISTS overture"
PGPASSWORD="$POSTGRES_PASSWORD" ogr2ogr -f PostgreSQL \
    "PG:host=127.0.0.1 port=$POSTGRES_PORT dbname=$POSTGRES_DB user=$POSTGRES_USER" "$DOSYA" \
    -nln overture.yer -overwrite -lco GEOMETRY_NAME=geom -lco FID=fid -nlt POINT -t_srs EPSG:4326

bilgi "Marketler ve OSM ile eşleştirme"
psql_db -f /sql/22_overture.sql
bilgi "Tamam"

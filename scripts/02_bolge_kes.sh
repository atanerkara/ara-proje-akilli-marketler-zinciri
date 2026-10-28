#!/usr/bin/env bash
# Bölge sınırını ve tamponlu alanı çıkarır, bölge PBF dosyasını keser.
source "$(dirname "$0")/lib.sh"
gerekli osmium ogr2ogr

[[ -f "$OSM_KAYNAK" ]] || { echo "HATA: $OSM_KAYNAK yok, önce 01_osm_indir.sh" >&2; exit 1; }

gecici="$(mktemp -d)"
trap 'rm -rf "$gecici"' EXIT

bilgi "Sınır ilişkisi çıkarılıyor: r$BOLGE_OSM_RELATION ($BOLGE_ADI)"
osmium getid -r -O "$OSM_KAYNAK" "r$BOLGE_OSM_RELATION" -o "$gecici/sinir.osm.pbf"

bilgi "Sınır ve ${BOLGE_TAMPON_M} m tampon GeoJSON'a yazılıyor (EPSG:$BOLGE_SRID üzerinde)"
rm -f "$BOLGE_SINIR" "$BOLGE_TAMPON"   # GeoJSON sürücüsü var olan dosyanın üzerine yazamıyor
ogr2ogr -f GeoJSON "$BOLGE_SINIR" "$gecici/sinir.osm.pbf" multipolygons \
    -where "osm_id = '$BOLGE_OSM_RELATION'" -select name -nln bolge_sinir
ogr2ogr -f GeoJSON "$BOLGE_TAMPON" "$BOLGE_SINIR" -dialect SQLite -nln bolge_tampon \
    -sql "SELECT ST_Transform(ST_Buffer(ST_Transform(geometry, $BOLGE_SRID), $BOLGE_TAMPON_M), 4326) AS geometry FROM bolge_sinir"

bilgi "Bölge kesiliyor"
osmium extract -O -p "$BOLGE_TAMPON" -s smart -S types=multipolygon,boundary \
    "$OSM_KAYNAK" -o "$gecici/bolge.osm.pbf"

mv "$gecici/bolge.osm.pbf" "$BOLGE_PBF"

osmium fileinfo -e "$BOLGE_PBF" | grep -E "Number of (nodes|ways|relations)"
bilgi "Tamam"

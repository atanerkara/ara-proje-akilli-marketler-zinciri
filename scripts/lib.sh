# Betiklerin ortak kullanacağı değişkenler ve psql yardımcıları.
set -euo pipefail

KOK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERI="$KOK/data"
source "$KOK/config/bolge.env"

OSM_KAYNAK="$VERI/$(basename "$OSM_KAYNAK_URL")"
BOLGE_PBF="$VERI/bolge.osm.pbf"
BOLGE_SINIR="$VERI/bolge_sinir.geojson"
BOLGE_TAMPON="$VERI/bolge_tampon.geojson"

gerekli() {
    for k in "$@"; do
        command -v "$k" >/dev/null || { echo "HATA: '$k' bulunamadı (README.md > Gereksinimler)" >&2; exit 1; }
    done
}

bilgi() { echo "==> $*"; }

if [[ -f "$KOK/.env" ]]; then source "$KOK/.env"; else source "$KOK/.env.example"; fi

psql_db() {
    docker compose -f "$KOK/compose.yaml" exec -T -e PGOPTIONS="-c client_min_messages=warning" db \
        psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 -q "$@"
}

db_calisiyor_mu() {
    [[ "$(docker inspect -f '{{.State.Health.Status}}' akilli-market-db 2>/dev/null)" == healthy ]] || {
        echo "HATA: veri tabanı çalışmıyor. Proje diski bağlıyken: docker compose up -d" >&2; exit 1; }
}

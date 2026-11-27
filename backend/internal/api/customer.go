package api

import (
	"math"
	"net/http"
)

var (
	marketsSQL = featureCollection(`
SELECT market_id AS id, ad AS name, marka AS brand, tur AS type, bolge_ici AS in_region,
       dugum_yaya IS NOT NULL AS walkable, geom
FROM musteri.market
WHERE $1::text IS NULL OR tur = $1::text`)

	nearestSQL = featureCollection(`
SELECT sira AS id, sira AS rank, market_id, ad AS name, marka AS brand, market_tur AS type,
       round(mesafe_m::numeric, 1) AS distance_m, round(sure_s::numeric) AS duration_s,
       round(kus_ucusu_m::numeric, 1) AS straight_line_m,
       ST_AsGeoJSON(rota_geom, 6)::jsonb AS route,
       market_geom AS geom
FROM musteri.en_yakin_market($1, $2, $3, $4, $5)`)
)

const routeSQL = `
SELECT json_build_object(
    'type', 'Feature',
    'geometry', ST_AsGeoJSON(r.geom, 6)::json,
    'properties', json_build_object(
        'market_id', $3::int,
        'mode', CASE $4::text WHEN 'yaya' THEN 'walk' ELSE 'drive' END,
        'distance_m', round(r.mesafe_m::numeric, 1),
        'duration_s', round(r.sure_s::numeric),
        'snap_m', round(r.baglanti_m::numeric, 1),
        'steps', (SELECT coalesce(json_agg(json_build_object(
                         'step', a.adim,
                         -- rota_adim bağlantı adımlarını 'bağlantı' olarak etiketliyor
                         'kind', CASE a.yol_adi WHEN 'bağlantı' THEN 'connector' ELSE 'road' END,
                         'road_name', CASE WHEN a.yol_adi IN ('bağlantı', '(isimsiz yol)') THEN NULL
                                           ELSE a.yol_adi END,
                         'distance_m', round(a.mesafe_m::numeric, 1),
                         'duration_s', round(a.sure_s::numeric)) ORDER BY a.adim), '[]'::json)
                  FROM musteri.rota_adim($1, $2, $3, $4) a)))::text
FROM musteri.rota($1, $2, $3, $4) r`

func (s *Server) markets(w http.ResponseWriter, r *http.Request) {
	typ, err := enumParam(r.URL.Query(), "type", marketTypes, nil)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	s.serveGeoJSON(w, r, "", marketsSQL, typ)
}

func (s *Server) nearestMarkets(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	lon, lat, err := lonLat(q)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	mode, err := enumParam(q, "mode", modes, ptr(modes["walk"]))
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	typ, err := enumParam(q, "type", marketTypes, nil)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	limit, err := intParam(q, "limit", 1, 1, maxNearestLimit)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	s.serveGeoJSON(w, r, "", nearestSQL, lon, lat, *mode, typ, limit)
}

func (s *Server) route(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	lon, lat, err := lonLat(q)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	if q.Get("market_id") == "" {
		writeError(w, http.StatusBadRequest, "market_id is required")
		return
	}
	marketID, err := intParam(q, "market_id", 0, 1, math.MaxInt32)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	mode, err := enumParam(q, "mode", modes, ptr(modes["walk"]))
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	s.serveGeoJSON(w, r, "no route found", routeSQL, lon, lat, marketID, *mode)
}

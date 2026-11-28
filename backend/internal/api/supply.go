package api

import "net/http"

// durak ve rota parçalarını tek FeatureCollection içinde döndürüyoruz
const tspSQL = `
WITH d AS (SELECT coalesce($1::text, public.parametre_metin('depo_secim')) AS depo_tur),
feature AS (
    SELECT 1 AS kind, s.sira, json_build_object(
        'type', 'Feature',
        'id', 'stop-' || s.sira,
        'geometry', ST_AsGeoJSON(s.geom, 6)::json,
        'properties', json_build_object(
            'kind', 'stop',
            'order', s.sira,
            'stop_type', CASE s.tur WHEN 'depo' THEN 'depot' WHEN 'sube' THEN 'branch' ELSE s.tur END,
            'name', s.ad,
            'neighbourhood', s.mahalle,
            'leg_duration_s', round(s.adim_sure_s::numeric),
            'leg_distance_m', round(s.adim_mesafe_m::numeric))) AS f
    FROM tedarik.tsp_durak s, d WHERE s.depo_tur = d.depo_tur
    UNION ALL
    SELECT 2, r.sira, json_build_object(
        'type', 'Feature',
        'id', 'leg-' || r.sira,
        'geometry', ST_AsGeoJSON(r.geom, 6)::json,
        'properties', json_build_object('kind', 'leg', 'to_stop', r.sira))
    FROM tedarik.tsp_rota r, d WHERE r.depo_tur = d.depo_tur
)
SELECT json_build_object(
    'type', 'FeatureCollection',
    'depot', CASE d.depo_tur WHEN 'gercek' THEN 'real' ELSE d.depo_tur END,
    'methods', (SELECT json_agg(json_build_object(
                    'method', CASE m.yontem
                        WHEN 'pgr_tsp_iyilestirme' THEN 'pgr_tsp_improved'
                        WHEN 'pgr_tsp' THEN 'pgr_tsp'
                        WHEN 'en_yakin_komsu' THEN 'nearest_neighbour'
                        WHEN 'rastgele_en_iyi' THEN 'random_best'
                        WHEN 'rastgele_ortalama' THEN 'random_average'
                        ELSE m.yontem END,
                    'duration_s', round(m.sure_s::numeric),
                    'distance_m', round(m.mesafe_m::numeric),
                    'improvement_pct', round(m.iyilesme_yuzde::numeric, 1)) ORDER BY m.maliyet)
                FROM tedarik.tsp_sonuc m WHERE m.depo_tur = d.depo_tur),
    'features', coalesce((SELECT json_agg(f ORDER BY kind, sira) FROM feature), '[]'::json))::text
FROM d
WHERE EXISTS (SELECT 1 FROM tedarik.tsp_sonuc m WHERE m.depo_tur = d.depo_tur)`

func (s *Server) tsp(w http.ResponseWriter, r *http.Request) {
	depot, err := enumParam(r.URL.Query(), "depot", depots, nil)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	s.serveGeoJSON(w, r, "no TSP result for this depot", tspSQL, depot)
}

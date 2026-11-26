package api

import "net/http"

var (
	regionSQL = featureCollection(`
SELECT relation_id AS id, ad AS name, round(alan_km2::numeric, 1) AS area_km2, sinir AS geom
FROM public.bolge`)

	serviceAreasSQL = featureCollection(`
SELECT market_id AS id, ad AS name, tur AS type, bolge_ici AS in_region,
       round(alan_km2::numeric, 2) AS area_km2,
       round(nufus::numeric) AS population,
       round(nufus_ilce_ici::numeric) AS population_in_region,
       round(yuk_orani::numeric, 2) AS load_ratio,
       CASE yuk WHEN 'asiri' THEN 'high' WHEN 'dusuk' THEN 'low' ELSE yuk END AS load,
       geom
FROM konum.hizmet_alani`)

	accessSQL = featureCollection(`
SELECT parca_id AS id, mahalle AS neighbourhood, round(nufus::numeric, 1) AS population, seyrek AS sparse,
       CASE WHEN seyrek THEN 'min' ELSE 'm' END AS unit,
       round(market_mesafe::numeric, 1) AS nearest_market,
       round(super_mesafe::numeric, 1) AS nearest_super,
       mini_erisim AS market_access, super_erisim AS super_access,
       geom
FROM konum.erisim_parca
WHERE nufus > 0 OR NOT $1::boolean`)

	needAreasSQL = featureCollection(`
SELECT bolge_id AS id, tur AS type, round(nufus::numeric) AS population,
       round(alan_km2::numeric, 2) AS area_km2, gereken_market AS required_markets,
       mahalleler AS neighbourhoods, geom
FROM konum.ihtiyac_bolge`)

	needSuggestionsSQL = featureCollection(`
SELECT oneri_id AS id, bolge_id AS need_area_id, tur AS type, round(nufus::numeric) AS population, geom
FROM konum.ihtiyac_oneri`)

	closureCandidatesSQL = featureCollection(`
SELECT market_id AS id, ad AS name, tur AS type, round(nufus::numeric) AS population,
       round(yuk_orani::numeric, 2) AS load_ratio,
       kapat_oneri AS recommended,
       alternatif_id AS alternative_id, alternatif_ad AS alternative_name,
       round(alternatif_yuru_m::numeric) AS alternative_walk_m,
       kalan_alternatif_id AS remaining_alternative_id,
       round(kalan_alternatif_yeni_yuk_orani::numeric, 2) AS remaining_alternative_new_load_ratio,
       geom
FROM konum.kapatma_aday`)

	expansionCandidatesSQL = featureCollection(`
SELECT market_id AS id, ad AS name, round(nufus::numeric) AS population,
       round(yuk_orani::numeric, 2) AS load_ratio, round(alan_km2::numeric, 2) AS area_km2,
       en_yakin_super_id AS nearest_super_id, en_yakin_super_ad AS nearest_super_name,
       round(en_yakin_super_yuru_m::numeric) AS nearest_super_walk_m,
       super_erisimde AS super_within_reach,
       geom
FROM konum.genisletme_aday`)
)

func (s *Server) region(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", regionSQL)
}

func (s *Server) serviceAreas(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", serviceAreasSQL)
}

func (s *Server) access(w http.ResponseWriter, r *http.Request) {
	all := r.URL.Query().Get("all")
	if all != "" && all != "true" && all != "false" {
		writeError(w, http.StatusBadRequest, "all must be true or false")
		return
	}
	s.serveGeoJSON(w, r, "", accessSQL, all != "true")
}

func (s *Server) needAreas(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", needAreasSQL)
}

func (s *Server) needSuggestions(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", needSuggestionsSQL)
}

func (s *Server) closureCandidates(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", closureCandidatesSQL)
}

func (s *Server) expansionCandidates(w http.ResponseWriter, r *http.Request) {
	s.serveGeoJSON(w, r, "", expansionCandidatesSQL)
}

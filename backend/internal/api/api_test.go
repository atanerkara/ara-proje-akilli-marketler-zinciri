package api

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestParams(t *testing.T) {
	q := url.Values{"lon": {"29.1"}, "lat": {"41.1"}, "mode": {"drive"}, "limit": {"3"}}
	lon, lat, err := lonLat(q)
	if err != nil || lon != 29.1 || lat != 41.1 {
		t.Fatalf("lonLat = %v, %v, %v", lon, lat, err)
	}
	mode, err := enumParam(q, "mode", modes, ptr("yaya"))
	if err != nil || *mode != "arac" {
		t.Fatalf("mode = %v, %v", mode, err)
	}
	typ, err := enumParam(q, "type", marketTypes, nil)
	if err != nil || typ != nil {
		t.Fatalf("absent type = %v, %v; want nil", typ, err)
	}
	if n, err := intParam(q, "limit", 1, 1, 10); err != nil || n != 3 {
		t.Fatalf("limit = %v, %v", n, err)
	}

	bad := []url.Values{
		{"lat": {"41"}},
		{"lon": {"x"}, "lat": {"41"}},
		{"lon": {"200"}, "lat": {"41"}},
		{"lon": {"29"}, "lat": {"NaN"}},
	}
	for _, q := range bad {
		if _, _, err := lonLat(q); err == nil {
			t.Errorf("lonLat(%v): want error", q)
		}
	}
	if _, err := enumParam(url.Values{"mode": {"bike"}}, "mode", modes, nil); err == nil {
		t.Error("mode=bike: want error")
	}
	if _, err := intParam(url.Values{"limit": {"11"}}, "limit", 1, 1, 10); err == nil {
		t.Error("limit=11: want error")
	}
}

// veritabanı yoksa veya ulaşılamıyorsa testleri atlıyoruz
func testServer(t *testing.T) (*pgxpool.Pool, http.Handler) {
	t.Helper()
	if os.Getenv("PGHOST") == "" && os.Getenv("DATABASE_URL") == "" {
		t.Skip("no database configured (PGHOST / DATABASE_URL)")
	}
	pool, err := pgxpool.New(context.Background(), os.Getenv("DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	if err := pool.Ping(context.Background()); err != nil {
		t.Skipf("database unavailable: %v", err)
	}
	t.Cleanup(pool.Close)
	return pool, New(pool).Routes()
}

type featureCollectionJSON struct {
	Type     string `json:"type"`
	Depot    string `json:"depot"`
	Methods  []map[string]any
	Features []struct {
		ID       any            `json:"id"`
		Geometry map[string]any `json:"geometry"`
		Props    map[string]any `json:"properties"`
	} `json:"features"`
}

func get(t *testing.T, h http.Handler, path string, wantStatus int, out any) {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	if rec.Code != wantStatus {
		t.Fatalf("GET %s: status %d, want %d: %s", path, rec.Code, wantStatus, rec.Body.String())
	}
	if out != nil {
		if err := json.Unmarshal(rec.Body.Bytes(), out); err != nil {
			t.Fatalf("GET %s: %v", path, err)
		}
	}
}

func count(t *testing.T, db *pgxpool.Pool, sql string) int {
	t.Helper()
	var n int
	if err := db.QueryRow(context.Background(), sql).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

// her koleksiyon uç noktası tablodaki satır sayısı kadar feature dönmeli
func TestCollections(t *testing.T) {
	db, h := testServer(t)
	cases := []struct{ path, countSQL string }{
		{"/api/region", "SELECT count(*) FROM public.bolge"},
		{"/api/location/service-areas", "SELECT count(*) FROM konum.hizmet_alani"},
		{"/api/location/access", "SELECT count(*) FROM konum.erisim_parca WHERE nufus > 0"},
		{"/api/location/access?all=true", "SELECT count(*) FROM konum.erisim_parca"},
		{"/api/location/need-areas", "SELECT count(*) FROM konum.ihtiyac_bolge"},
		{"/api/location/need-suggestions", "SELECT count(*) FROM konum.ihtiyac_oneri"},
		{"/api/location/closure-candidates", "SELECT count(*) FROM konum.kapatma_aday"},
		{"/api/location/expansion-candidates", "SELECT count(*) FROM konum.genisletme_aday"},
		{"/api/markets", "SELECT count(*) FROM musteri.market"},
		{"/api/markets?type=super", "SELECT count(*) FROM musteri.market WHERE tur = 'super'"},
		{"/api/supply/tsp?depot=ideal", "SELECT (SELECT count(*) FROM tedarik.tsp_durak WHERE depo_tur = 'ideal') + (SELECT count(*) FROM tedarik.tsp_rota WHERE depo_tur = 'ideal')"},
		{"/api/supply/tsp?depot=real", "SELECT (SELECT count(*) FROM tedarik.tsp_durak WHERE depo_tur = 'gercek') + (SELECT count(*) FROM tedarik.tsp_rota WHERE depo_tur = 'gercek')"},
	}
	for _, c := range cases {
		t.Run(c.path, func(t *testing.T) {
			var fc featureCollectionJSON
			get(t, h, c.path, http.StatusOK, &fc)
			if fc.Type != "FeatureCollection" {
				t.Fatalf("type = %q", fc.Type)
			}
			if want := count(t, db, c.countSQL); len(fc.Features) != want || want == 0 {
				t.Fatalf("%d features, table has %d", len(fc.Features), want)
			}
			for _, f := range fc.Features {
				if f.Geometry["type"] == nil || f.Geometry["coordinates"] == nil {
					t.Fatalf("feature %v has no geometry", f.ID)
				}
			}
		})
	}
}

func TestTSPMethods(t *testing.T) {
	_, h := testServer(t)
	var fc featureCollectionJSON
	get(t, h, "/api/supply/tsp?depot=real", http.StatusOK, &fc)
	if fc.Depot != "real" || len(fc.Methods) == 0 {
		t.Fatalf("depot = %q, %d methods", fc.Depot, len(fc.Methods))
	}

	if fc.Methods[0]["method"] != "pgr_tsp_improved" || fc.Methods[len(fc.Methods)-1]["method"] != "random_average" {
		t.Fatalf("methods = %v", fc.Methods)
	}
}

func TestNearestMatchesSQL(t *testing.T) {
	db, h := testServer(t)

	rows, err := db.Query(context.Background(), `
SELECT ST_X(geom) + 0.002, ST_Y(geom) + 0.001 FROM musteri.market
WHERE bolge_ici AND dugum_yaya IS NOT NULL ORDER BY market_id LIMIT 5`)
	if err != nil {
		t.Fatal(err)
	}
	var points [][2]float64
	for rows.Next() {
		var p [2]float64
		if err := rows.Scan(&p[0], &p[1]); err != nil {
			t.Fatal(err)
		}
		points = append(points, p)
	}
	if rows.Err() != nil || len(points) == 0 {
		t.Fatalf("no sample points: %v", rows.Err())
	}

	for _, p := range points {
		for _, mode := range []string{"walk", "drive"} {
			for _, typ := range []string{"", "mini", "super"} {
				path := fmt.Sprintf("/api/markets/nearest?lon=%v&lat=%v&mode=%s&limit=3", p[0], p[1], mode)
				var sqlType *string
				if typ != "" {
					path += "&type=" + typ
					sqlType = ptr(typ)
				}
				var fc featureCollectionJSON
				get(t, h, path, http.StatusOK, &fc)

				r, err := db.Query(context.Background(),
					`SELECT market_id, mesafe_m FROM musteri.en_yakin_market($1, $2, $3, $4, 3) ORDER BY sira`,
					p[0], p[1], modes[mode], sqlType)
				if err != nil {
					t.Fatal(err)
				}
				i := 0
				for r.Next() {
					var id int
					var dist float64
					if err := r.Scan(&id, &dist); err != nil {
						t.Fatal(err)
					}
					if i >= len(fc.Features) {
						t.Fatalf("%s: fewer features than SQL rows", path)
					}
					f := fc.Features[i].Props
					if int(f["market_id"].(float64)) != id || math.Abs(f["distance_m"].(float64)-dist) > 0.05 {
						t.Fatalf("%s #%d: service %v / %v, SQL %d / %.1f", path, i+1, f["market_id"], f["distance_m"], id, dist)
					}
					if f["route"] == nil {
						t.Fatalf("%s #%d: no route", path, i+1)
					}
					i++
				}
				r.Close()
				if i != len(fc.Features) {
					t.Fatalf("%s: %d features, SQL %d rows", path, len(fc.Features), i)
				}
			}
		}
	}
}

func TestRoute(t *testing.T) {
	db, h := testServer(t)
	var lon, lat float64
	var id int
	if err := db.QueryRow(context.Background(), `
SELECT market_id, ST_X(geom) + 0.004, ST_Y(geom) + 0.003 FROM musteri.market
WHERE bolge_ici AND dugum_yaya IS NOT NULL ORDER BY market_id LIMIT 1`).Scan(&id, &lon, &lat); err != nil {
		t.Fatal(err)
	}
	for _, mode := range []string{"walk", "drive"} {
		var f struct {
			Type     string         `json:"type"`
			Geometry map[string]any `json:"geometry"`
			Props    struct {
				Mode      string  `json:"mode"`
				DistanceM float64 `json:"distance_m"`
				Steps     []struct {
					Kind      string  `json:"kind"`
					DistanceM float64 `json:"distance_m"`
				} `json:"steps"`
			} `json:"properties"`
		}
		get(t, h, fmt.Sprintf("/api/route?lon=%f&lat=%f&market_id=%d&mode=%s", lon, lat, id, mode), http.StatusOK, &f)
		if f.Type != "Feature" || f.Geometry["type"] != "LineString" || f.Props.Mode != mode {
			t.Fatalf("%s: %+v", mode, f)
		}

		sum := 0.0
		for _, s := range f.Props.Steps {
			sum += s.DistanceM
		}
		if len(f.Props.Steps) == 0 || math.Abs(sum-f.Props.DistanceM) > 0.1*float64(len(f.Props.Steps)) {
			t.Fatalf("%s: steps sum %.1f m, route %.1f m", mode, sum, f.Props.DistanceM)
		}
	}
}

func TestErrors(t *testing.T) {
	_, h := testServer(t)
	cases := []struct {
		path   string
		status int
	}{
		{"/api/markets/nearest?lon=0&lat=0", http.StatusUnprocessableEntity},
		{"/api/markets/nearest?lat=41", http.StatusBadRequest},
		{"/api/markets/nearest?lon=29&lat=41&mode=bike", http.StatusBadRequest},
		{"/api/route?lon=29&lat=41", http.StatusBadRequest},
		{"/api/supply/tsp?depot=x", http.StatusBadRequest},
		{"/api/nope", http.StatusNotFound},
	}
	for _, c := range cases {
		var body map[string]string
		get(t, h, c.path, c.status, &body)
		if body["error"] == "" {
			t.Errorf("%s: no error message", c.path)
		}
	}
}

func TestUnknownMarket(t *testing.T) {
	db, h := testServer(t)
	var lon, lat float64
	if err := db.QueryRow(context.Background(),
		`SELECT ST_X(geom), ST_Y(geom) FROM musteri.market WHERE dugum_yaya IS NOT NULL LIMIT 1`).Scan(&lon, &lat); err != nil {
		t.Fatal(err)
	}
	var body map[string]string
	get(t, h, fmt.Sprintf("/api/route?lon=%v&lat=%v&market_id=%d", lon, lat, math.MaxInt32), http.StatusNotFound, &body)
}

func TestHealth(t *testing.T) {
	_, h := testServer(t)
	var body map[string]string
	get(t, h, "/health", http.StatusOK, &body)
	if body["status"] != "ok" || body["region"] == "" {
		t.Fatalf("health = %v", body)
	}
}

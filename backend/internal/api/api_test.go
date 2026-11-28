package api

import (
	"context"
	"encoding/json"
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

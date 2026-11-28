package api

// Servis sadece istek parametrelerini kontrol edip tek SQL çalıştırıyor;
// hesapların hepsi veritabanında.
import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

const QueryTimeout = 30 * time.Second

// SQL fonksiyonlarından gelen hata kodları (RAISE ... ERRCODE)
const (
	codePointTooFar       = "AM001"
	codeMarketUnreachable = "AM002"
)

const geoJSONDigits = 6

type Server struct {
	db *pgxpool.Pool
}

func New(db *pgxpool.Pool) *Server {
	return &Server{db: db}
}

func (s *Server) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.health)
	mux.HandleFunc("GET /api/region", s.region)

	mux.HandleFunc("GET /api/location/service-areas", s.serviceAreas)
	mux.HandleFunc("GET /api/location/access", s.access)
	mux.HandleFunc("GET /api/location/need-areas", s.needAreas)
	mux.HandleFunc("GET /api/location/need-suggestions", s.needSuggestions)
	mux.HandleFunc("GET /api/location/closure-candidates", s.closureCandidates)
	mux.HandleFunc("GET /api/location/expansion-candidates", s.expansionCandidates)

	mux.HandleFunc("GET /api/supply/tsp", s.tsp)

	mux.HandleFunc("GET /api/markets", s.markets)
	mux.HandleFunc("GET /api/markets/nearest", s.nearestMarkets)
	mux.HandleFunc("GET /api/route", s.route)
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		writeError(w, http.StatusNotFound, "not found")
	})
	return logRequests(mux)
}

func (s *Server) health(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), QueryTimeout)
	defer cancel()
	var region string
	if err := s.db.QueryRow(ctx, `SELECT public.parametre_metin('bolge_adi')`).Scan(&region); err != nil {
		slog.Error("health check", "err", err)
		writeError(w, http.StatusServiceUnavailable, "database unavailable")
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok", "region": region})
}

// tek SQL sorgusunun döndürdüğü satırları FeatureCollection JSON metnine çevirir
func featureCollection(inner string) string {
	return fmt.Sprintf(`SELECT json_build_object(
    'type', 'FeatureCollection',
    'features', coalesce(json_agg(json_build_object(
        'type', 'Feature',
        'id', t.id,
        'geometry', ST_AsGeoJSON(t.geom, %d)::json,
        'properties', to_jsonb(t) - 'id' - 'geom') ORDER BY t.id), '[]'::json))::text
FROM (%s) t`, geoJSONDigits, inner)
}

func (s *Server) serveGeoJSON(w http.ResponseWriter, r *http.Request, notFound, sql string, args ...any) {
	ctx, cancel := context.WithTimeout(r.Context(), QueryTimeout)
	defer cancel()
	var body *string
	err := s.db.QueryRow(ctx, sql, args...).Scan(&body)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && body == nil) {
		writeError(w, http.StatusNotFound, notFound)
		return
	}
	if err != nil {
		writeDBError(w, r, err)
		return
	}
	w.Header().Set("Content-Type", "application/geo+json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte(*body))
}

// tanıdık hata kodlarını HTTP durumuna çevirir, diğerlerini loglayıp 500 döner
func writeDBError(w http.ResponseWriter, r *http.Request, err error) {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case codePointTooFar:
			writeError(w, http.StatusUnprocessableEntity, "point is too far from the road network")
			return
		case codeMarketUnreachable:
			writeError(w, http.StatusNotFound, "market not found or not reachable in this mode")
			return
		}
	}
	if errors.Is(err, context.DeadlineExceeded) {
		writeError(w, http.StatusGatewayTimeout, "query timed out")
		return
	}
	slog.Error("query failed", "path", r.URL.Path, "err", err)
	writeError(w, http.StatusInternalServerError, "internal error")
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

func logRequests(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		rec := &statusRecorder{ResponseWriter: w, status: http.StatusOK}
		next.ServeHTTP(rec, r)
		slog.Info("request", "method", r.Method, "path", r.URL.Path, "status", rec.status,
			"duration_ms", time.Since(start).Milliseconds())
	})
}

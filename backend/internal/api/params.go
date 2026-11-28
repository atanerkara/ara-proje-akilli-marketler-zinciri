package api

import (
	"fmt"
	"maps"
	"net/url"
	"slices"
	"strconv"
	"strings"
)

// API değerleri İngilizce, SQL fonksiyonlarındaki karşılıkları Türkçe
var (
	modes = map[string]string{"walk": "yaya", "drive": "arac"}

	marketTypes = map[string]string{"mini": "mini", "super": "super"}
	depots      = map[string]string{"ideal": "ideal", "real": "gercek"}
)

const maxNearestLimit = 10

type paramError struct{ msg string }

func (e *paramError) Error() string { return e.msg }

func badParam(format string, args ...any) error {
	return &paramError{fmt.Sprintf(format, args...)}
}

func lonLat(q url.Values) (lon, lat float64, err error) {
	if lon, err = floatParam(q, "lon", -180, 180); err != nil {
		return
	}
	lat, err = floatParam(q, "lat", -90, 90)
	return
}

func floatParam(q url.Values, name string, min, max float64) (float64, error) {
	s := q.Get(name)
	if s == "" {
		return 0, badParam("%s is required", name)
	}
	v, err := strconv.ParseFloat(s, 64)

	// NaN karşılaştırmalarda false döndüğü için !(...) ile yakalanıyor
	if err != nil || !(v >= min && v <= max) {
		return 0, badParam("%s must be a number between %g and %g", name, min, max)
	}
	return v, nil
}

func intParam(q url.Values, name string, def, min, max int) (int, error) {
	s := q.Get(name)
	if s == "" {
		return def, nil
	}
	v, err := strconv.Atoi(s)
	if err != nil || v < min || v > max {
		return 0, badParam("%s must be an integer between %d and %d", name, min, max)
	}
	return v, nil
}

func enumParam(q url.Values, name string, values map[string]string, def *string) (*string, error) {
	s := q.Get(name)
	if s == "" {
		return def, nil
	}
	v, ok := values[s]
	if !ok {
		return nil, badParam("%s must be one of %s", name, keys(values))
	}
	return &v, nil
}

func keys(m map[string]string) string {
	return strings.Join(slices.Sorted(maps.Keys(m)), ", ")
}

func ptr(s string) *string { return &s }

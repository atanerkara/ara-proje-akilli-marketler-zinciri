package api

import (
	"fmt"
	"maps"
	"net/url"
	"slices"
	"strings"
)

var depots = map[string]string{"ideal": "ideal", "real": "gercek"}

type paramError struct{ msg string }

func (e *paramError) Error() string { return e.msg }

func badParam(format string, args ...any) error {
	return &paramError{fmt.Sprintf(format, args...)}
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

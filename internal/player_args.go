package internal

import (
	"strings"
)

func isHTTPStreamLink(link string) bool {
	scheme, _, ok := strings.Cut(strings.TrimSpace(link), "://")
	return ok && (strings.EqualFold(scheme, "http") || strings.EqualFold(scheme, "https"))
}

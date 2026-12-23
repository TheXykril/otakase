package internal

import (
	"fmt"
	"time"
)

// Streaming hosts go down for days at a time, and nothing in a search run
// remembers that. Every search paid the full timeout for a host that had already
// failed moments earlier -- for a host whose domain has lapsed that is a
// guaranteed wasted round trip on every single query.
//
// providerHealth records consecutive unreachable failures per provider and skips
// a provider for a short cooldown once it has clearly stopped answering. Only
// network-level failures count: a provider that answers "no results" is working
// fine and must never be cooled down.

// errProviderCooling reports that a provider is being skipped after repeated
// failures. It is not a user-facing error on its own.
type errProviderCooling struct {
	provider string
	until    time.Time
}

func (e *errProviderCooling) Error() string {
	remaining := time.Until(e.until).Round(time.Second)
	if remaining < 0 {
		remaining = 0
	}
	return fmt.Sprintf("skipped: %s failed repeatedly, retrying in %s", e.provider, remaining)
}

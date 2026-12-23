package main

import (
	"fmt"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/thexykril/otakase/internal/providers"
	"github.com/thexykril/otakase/internal/sources"
)

// Searches that any working source finds something for. The 18+ sources carry
// nothing under a general title.
const (
	generalQuery = "one piece"
	adultQuery   = "overflow"
)

// result is how one source answered a search.
type result struct {
	name  string
	adult bool
	found int
	took  time.Duration
	err   error
}

func (r result) ok() bool { return r.err == nil && r.found > 0 }

// checkSources searches every source at the same time.
func checkSources(client *http.Client) []result {
	names := slices.Concat(sources.General, sources.Adult)
	results := make([]result, len(names))
	var wg sync.WaitGroup
	for i, name := range names {
		wg.Go(func() {
			source, _ := sources.New(name, client)
			results[i] = check(source, i >= len(sources.General))
		})
	}
	wg.Wait()
	return results
}

// check searches one source. A site that changed its pages can trip the code
// reading them; that fails the source, not the whole report.
func check(source providers.Provider, adult bool) (r result) {
	r = result{name: source.Name(), adult: adult}
	query := generalQuery
	if adult {
		query = adultQuery
	}
	start := time.Now()
	defer func() {
		r.took = time.Since(start)
		if p := recover(); p != nil {
			r.err = fmt.Errorf("could not read the site: %v", p)
		}
	}()
	shows, err := source.SearchAnime(query, "sub")
	r.found, r.err = len(shows), err
	return r
}

func working(results []result) int {
	n := 0
	for _, r := range results {
		if r.ok() {
			n++
		}
	}
	return n
}

// report prints a source per block, in the form the bot parses
// (bot/providers.go): a mark, the name and who it is for in brackets, then
// what it answered on a line of its own.
func report(results []result) string {
	var b strings.Builder
	b.WriteString("Provider status\n\n")
	for _, r := range results {
		mark, audience := "✗", "general"
		if r.ok() {
			mark = "✓"
		}
		if r.adult {
			audience = "18+"
		}
		fmt.Fprintf(&b, "  %s %-12s [%s]\n      %s\n\n", mark, r.name, audience, r.answer())
	}
	fmt.Fprintf(&b, "%d of %d providers returned results.\n", working(results), len(results))
	return b.String()
}

// answer is what the source said, on one line.
func (r result) answer() string {
	took := r.took.Round(time.Millisecond)
	switch {
	case r.err != nil:
		return fmt.Sprintf("FAILED after %s: %s", took, strings.Join(strings.Fields(r.err.Error()), " "))
	case r.found == 0:
		return fmt.Sprintf("no results in %s", took)
	}
	return fmt.Sprintf("%d result(s) in %s", r.found, took)
}

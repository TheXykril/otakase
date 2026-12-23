package main

import (
	"errors"
	"testing"
	"time"

	"github.com/thexykril/otakase/internal/providers"
)

type fakeSource struct {
	search func(query string) ([]providers.SelectionOption, error)
}

func (fakeSource) Name() string { return "fake" }
func (f fakeSource) SearchAnime(query, _ string) ([]providers.SelectionOption, error) {
	return f.search(query)
}
func (fakeSource) EpisodesList(string, string) ([]string, error) { return nil, nil }

func TestCheckAsksForATitleTheSourceCarries(t *testing.T) {
	for adult, want := range map[bool]string{false: generalQuery, true: adultQuery} {
		r := check(fakeSource{func(query string) ([]providers.SelectionOption, error) {
			if query != want {
				t.Errorf("adult %v: searched %q, want %q", adult, query, want)
			}
			return make([]providers.SelectionOption, 3), nil
		}}, adult)
		if !r.ok() || r.found != 3 || r.adult != adult {
			t.Errorf("adult %v: %+v", adult, r)
		}
	}
}

func TestCheckSurvivesASourceThatPanics(t *testing.T) {
	r := check(fakeSource{func(string) ([]providers.SelectionOption, error) {
		var page []string
		return nil, errors.New(page[0])
	}}, false)
	if r.ok() || r.err == nil {
		t.Fatalf("a panic counted as an answer: %+v", r)
	}
}

func TestReport(t *testing.T) {
	out := report([]result{
		{name: "anizone", found: 56, took: 161 * time.Millisecond},
		{name: "anikoto", took: time.Second, err: errors.New("Post \"https://anikoto.example/\":\n EOF")},
		{name: "megavid", took: 200 * time.Millisecond},
		{name: "sukebei", adult: true, found: 2, took: 2 * time.Second},
	})
	want := `Provider status

  ✓ anizone      [general]
      56 result(s) in 161ms

  ✗ anikoto      [general]
      FAILED after 1s: Post "https://anikoto.example/": EOF

  ✗ megavid      [general]
      no results in 200ms

  ✓ sukebei      [18+]
      2 result(s) in 2s

2 of 4 providers returned results.
`
	if out != want {
		t.Fatalf("got\n%s\nwant\n%s", out, want)
	}
}

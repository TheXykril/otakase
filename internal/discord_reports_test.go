package internal

import (
	"errors"
	"strings"
	"testing"
	"time"
)

func TestProviderReportDue(t *testing.T) {
	now := time.Date(2026, 10, 14, 12, 0, 0, 0, time.UTC)
	st := &providerReportState{}
	steps := []struct {
		ok    bool
		after time.Duration
		want  bool
	}{
		{true, 0, true},                 // first word on a source
		{true, 10 * time.Minute, false}, // works again: not before an hour
		{false, 0, true},                // fails: sent at once
		{false, time.Minute, false},     // fails again: once is enough
		{true, time.Minute, true},       // works after failing: sent
		{false, time.Minute, true},      // fails again after working
		{true, time.Minute, true},
		{false, time.Minute, true}, // the third failure this run
		{true, time.Minute, true},
		{false, time.Minute, false}, // no fourth
		{true, 30 * time.Minute, false},
		{true, 31 * time.Minute, true}, // an hour since the last success
		{true, 59 * time.Minute, false},
		{true, 2 * time.Minute, true},
		{false, 24 * time.Hour, false}, // still capped for the run
	}
	for i, s := range steps {
		now = now.Add(s.after)
		if got := providerReportDue(st, s.ok, now); got != s.want {
			t.Fatalf("step %d (ok=%t): due=%t, want %t", i, s.ok, got, s.want)
		}
	}
}

func TestCleanProviderError(t *testing.T) {
	err := errors.New(`no results for "Frieren" from https://example.org/api?q=frieren: Post 'x': EOF`)
	got := cleanProviderError(err)
	if strings.Contains(got, "Frieren") || strings.Contains(got, "example.org") {
		t.Fatalf("leaks the show or the host: %q", got)
	}
	if got != "no results for … from <url> Post …: EOF" {
		t.Fatalf("cleanProviderError = %q", got)
	}
	if len([]rune(cleanProviderError(errors.New(strings.Repeat("x", 500))))) != providerErrorMax {
		t.Fatal("not clipped")
	}
}

func TestNoteProviderResultOnlyWhenLinked(t *testing.T) {
	config := newDiscordTestConfig(t, "http://bot.invalid")
	previousConfig := GetGlobalConfig()
	SetGlobalConfig(config)
	sent := make(chan providerReportBody, 10)
	previousSend := sendProviderReport
	sendProviderReport = func(_ *Config, token string, body providerReportBody) {
		if token != "tok" {
			t.Errorf("token %q", token)
		}
		sent <- body
	}
	providerReports.m = map[string]*providerReportState{}
	t.Cleanup(func() {
		SetGlobalConfig(previousConfig)
		sendProviderReport = previousSend
		providerReports.m = map[string]*providerReportState{}
	})

	noteProviderResult("anizone", "search", errors.New("connection refused"))
	select {
	case body := <-sent:
		t.Fatalf("sent while not linked: %+v", body)
	case <-time.After(50 * time.Millisecond):
	}

	if err := saveDiscordLink(config, discordLink{Token: "tok"}); err != nil {
		t.Fatal(err)
	}
	noteProviderResult("AniZone", "search", errors.New(`Get "https://x.example/s": connection refused`))
	noteProviderResult("anizone", "episode", errors.New("connection reset"))  // a second failure: not again
	noteProviderResult("anikoto", "search", errors.New(`no results for "x"`)) // answered: it works
	noteProviderResult("kickassanime", "search", &errProviderCooling{provider: "kickassanime"})
	var got []providerReportBody
	for len(got) < 2 {
		select {
		case body := <-sent:
			got = append(got, body)
		case <-time.After(time.Second):
			t.Fatalf("only %d reports: %+v", len(got), got)
		}
	}
	select {
	case body := <-sent:
		t.Fatalf("extra report: %+v", body)
	case <-time.After(50 * time.Millisecond):
	}
	byName := map[string]providerReportBody{}
	for _, b := range got {
		byName[b.Provider] = b
	}
	if b := byName["anizone"]; b.OK || b.Kind != "search" || b.Error != "Get …: connection refused" {
		t.Fatalf("anizone: %+v", b)
	}
	if b := byName["anikoto"]; !b.OK || b.Error != "" {
		t.Fatalf("anikoto: %+v", b)
	}
}

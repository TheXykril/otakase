package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bwmarrin/discordgo"
)

func TestNotifyAction(t *testing.T) {
	for text, kind := range map[string]string{"": "", "Update": "update", " 154587 ": "show", "https://otakase.com/wiki": "link"} {
		a, err := notifyAction(text)
		if err != nil {
			t.Fatalf("%q: %v", text, err)
		}
		if got, _ := a["kind"].(string); got != kind {
			t.Errorf("%q is %q, want %q", text, got, kind)
		}
	}
	for _, text := range []string{"http://otakase.com", "otakase.com", "-4", "https://"} {
		if _, err := notifyAction(text); err == nil {
			t.Errorf("%q should be refused", text)
		}
	}
}

func TestSendNotice(t *testing.T) {
	var got []map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		got = append(got, body)
		if body["title"] == "bad" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Links can only go to otakase.com."})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{})
	}))
	t.Cleanup(srv.Close)
	b := appTestBot(t)
	b.cfg.AccountURL, b.cfg.AccountSecret = srv.URL, "shared-secret"
	d := notifyDraft{user: "1", target: "desktop", from: "26.7.0", days: 3, title: "Hi", tests: 1}
	if err := b.sendNotice("d1", d, true); err != nil {
		t.Fatal(err)
	}
	if err := b.sendNotice("d1", d, false); err != nil {
		t.Fatal(err)
	}
	if got[0]["test"] != true || got[0]["platforms"] != nil || got[0]["from"] != "" {
		t.Errorf("a test skips the filters: %v", got[0])
	}
	if got[1]["test"] != false || len(got[1]["platforms"].([]any)) != 3 || got[1]["from"] != "26.7.0" {
		t.Errorf("send: %v", got[1])
	}
	if got[0]["key"] == got[1]["key"] {
		t.Error("a test must not count as the send")
	}
	d.title = "bad"
	if err := b.sendNotice("d2", d, false); err == nil || notifyProblem(err) != "Links can only go to otakase.com." {
		t.Errorf("reason: %v", err)
	}
}

func TestNotifyDraftIsItsWriters(t *testing.T) {
	keepNotifyDraft("mine", notifyDraft{user: "1", made: time.Now()})
	keepNotifyDraft("old", notifyDraft{user: "1", made: time.Now().Add(-notifyDraftLife - time.Hour)})
	keepNotifyDraft("next", notifyDraft{user: "1", made: time.Now()})
	if _, ok := notifyDraftOf("mine", "2"); ok {
		t.Error("someone else's draft")
	}
	if _, ok := notifyDraftOf("mine", "1"); !ok {
		t.Error("own draft missing")
	}
	if _, ok := notifyDraftOf("old", "1"); ok {
		t.Error("old draft kept")
	}
}

func TestNotifyPreview(t *testing.T) {
	e, comps := notifyPreview("x", notifyDraft{target: "tv", to: "26.6.0", days: 14, title: "T"}, "note")
	if e.Fields[1].Value != "26.6.0 and older" || !strings.Contains(e.Footer.Text, "note") {
		t.Errorf("%+v", e)
	}
	if n := len(comps[0].(discordgo.ActionsRow).Components); n != 4 {
		t.Errorf("%d buttons", n)
	}
}

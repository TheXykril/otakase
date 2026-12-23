package kickassanime

import (
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/thexykril/otakase/internal/providerhost"
)

// The site changes its address and redirects the old one. A redirected POST
// arrives as a GET, which the search answers with 404.
func TestSearchAfterTheSiteMoved(t *testing.T) {
	calls := 0
	moved := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		body, _ := io.ReadAll(r.Body)
		if r.Method != http.MethodPost || string(body) != `{"query":"frieren"}` {
			http.NotFound(w, r)
			return
		}
		io.WriteString(w, `[{"slug":"frieren-1","title":"Frieren"}]`)
	}))
	defer moved.Close()
	old := httptest.NewServer(http.RedirectHandler(moved.URL+"/api/search", http.StatusMovedPermanently))
	defer old.Close()

	client, was := providerhost.HTTPClient, siteURL()
	providerhost.HTTPClient = func() *http.Client { return http.DefaultClient }
	site.url = old.URL
	defer func() { providerhost.HTTPClient, site.url = client, was }()

	for range 2 {
		list, err := searchShows("frieren")
		if err != nil || len(list) != 1 || list[0].Slug != "frieren-1" {
			t.Fatalf("got %v, %v", list, err)
		}
	}
	if referer() != moved.URL+"/" {
		t.Errorf("the site is still %s", siteURL())
	}
	if calls != 3 { // the redirect, then one per search
		t.Errorf("%d calls to the new address, want 3", calls)
	}
}

// A network that blocks the site can redirect to a page of its own. That is
// not where the site moved.
func TestBlockPageIsNotTheNewAddress(t *testing.T) {
	page := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "<html>This site is blocked.</html>")
	}))
	defer page.Close()
	blocked := httptest.NewServer(http.RedirectHandler(page.URL, http.StatusMovedPermanently))
	defer blocked.Close()

	client, was := providerhost.HTTPClient, siteURL()
	providerhost.HTTPClient = func() *http.Client { return http.DefaultClient }
	site.url = blocked.URL
	defer func() { providerhost.HTTPClient, site.url = client, was }()

	if _, err := searchShows("frieren"); err == nil {
		t.Error("a block page passed for an answer")
	}
	if siteURL() != blocked.URL {
		t.Errorf("the site is now %s", siteURL())
	}
}

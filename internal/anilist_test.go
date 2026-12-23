package internal

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

// aniListCall is one request the fake AniList received.
type aniListCall struct {
	Query     string                 `json:"query"`
	Variables map[string]interface{} `json:"variables"`
	Auth      string                 `json:"-"`
}

// fakeAniList points every AniList request at a local server that answers
// with reply. There is no global config, so the token a test passes is the
// one sent, and 429 back-off does not sleep.
func fakeAniList(t *testing.T, reply func(call aniListCall, n int) (int, string)) *[]aniListCall {
	t.Helper()
	var mu sync.Mutex
	calls := []aniListCall{}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		var call aniListCall
		_ = json.Unmarshal(body, &call)
		call.Auth = r.Header.Get("Authorization")
		mu.Lock()
		calls = append(calls, call)
		n := len(calls)
		mu.Unlock()
		status, answer := reply(call, n)
		if status == http.StatusTooManyRequests {
			w.Header().Set("Retry-After", "7")
		}
		w.WriteHeader(status)
		io.WriteString(w, answer)
	}))
	t.Cleanup(server.Close)

	oldEndpoint, oldSleep, oldConfig := anilistEndpoint, aniListSleep, globalConfig
	anilistEndpoint = server.URL
	aniListSleep = func(time.Duration) {}
	globalConfig = nil
	t.Cleanup(func() {
		anilistEndpoint, aniListSleep, globalConfig = oldEndpoint, oldSleep, oldConfig
	})
	return &calls
}

func answerAlways(body string) func(aniListCall, int) (int, string) {
	return func(aniListCall, int) (int, string) { return http.StatusOK, body }
}

func TestMediaDisplayTitleFallsBackToID(t *testing.T) {
	title := mediaDisplayTitle(Media{ID: 42}, &Config{AnimeNameLanguage: "english"})
	if title != "42" {
		t.Fatalf("expected ID fallback for empty titles, got %q", title)
	}
	if got := mediaDisplayTitle(Media{}, nil); got != "Unknown Anime" {
		t.Fatalf("no title and no ID = %q", got)
	}
	if got := mediaDisplayTitle(Media{Title: AnimeTitle{Japanese: "例"}}, nil); got != "例" {
		t.Fatalf("native title was not used as the last resort: %q", got)
	}
}

func TestAniListRetryDelay(t *testing.T) {
	withHeader := &http.Response{Header: http.Header{"Retry-After": {" 9 "}}}
	if got := aniListRetryDelay(withHeader, 0); got != 9*time.Second {
		t.Fatalf("Retry-After ignored: %v", got)
	}
	bad := &http.Response{Header: http.Header{"Retry-After": {"soon"}}}
	if got := aniListRetryDelay(bad, 2); got != 6*time.Second {
		t.Fatalf("fallback delay = %v, want 6s", got)
	}
	if got := aniListRetryDelay(nil, 0); got != 2*time.Second {
		t.Fatalf("nil response delay = %v", got)
	}
}

func TestAniListRequestGivesUpAfterFiveRateLimits(t *testing.T) {
	calls := fakeAniList(t, func(aniListCall, int) (int, string) {
		return http.StatusTooManyRequests, "Too Many Requests."
	})
	_, err := makePostRequest(anilistEndpoint, `query { Viewer { id } }`, nil, nil)
	if len(*calls) != 5 {
		t.Fatalf("sent %d times, want 5", len(*calls))
	}
	// The stats page tells a rate limit apart by this wording.
	if !isRateLimitError(err) || !strings.HasPrefix(err.Error(), "failed with status 429") {
		t.Fatalf("err = %v", err)
	}
}

func TestMakePostRequestDecodesIntoAMap(t *testing.T) {
	calls := fakeAniList(t, answerAlways(`{"data":{"Media":{"idMal":12}}}`))
	headers := map[string]string{"Authorization": "Bearer abc", "Content-Type": "application/json"}
	response, err := makePostRequest(anilistEndpoint, "q", map[string]interface{}{"id": 1}, headers)
	if err != nil {
		t.Fatal(err)
	}
	media := response["data"].(map[string]interface{})["Media"].(map[string]interface{})
	if media["idMal"] != float64(12) {
		t.Fatalf("response = %#v", response)
	}
	if (*calls)[0].Auth != "Bearer abc" || (*calls)[0].Variables["id"] != float64(1) {
		t.Fatalf("call = %#v", (*calls)[0])
	}
	if headers["Authorization"] != "Bearer abc" {
		t.Fatal("caller's headers were changed")
	}
}

func TestGetAnimeDataByID(t *testing.T) {
	fakeAniList(t, answerAlways(`{"data":{"Media":{"id":5,"idMal":50,"isAdult":false,"episodes":null,
		"duration":24,"status":"NOT_YET_RELEASED","title":{"romaji":"Go","english":"Five","native":"五"},
		"coverImage":{"large":"5.jpg"},"nextAiringEpisode":{"episode":1}}}}`))
	anime, err := GetAnimeDataByID(5, "tok")
	if err != nil {
		t.Fatal(err)
	}
	if anime.AnilistId != 5 || anime.MalId != 50 || anime.TotalEpisodes != 0 || anime.Ep.Duration != 24*60 ||
		anime.Title.English != "Five" || anime.CoverImage != "5.jpg" || !anime.IsAiring {
		t.Fatalf("anime = %#v", anime)
	}

	fakeAniList(t, answerAlways(`{"data":{"Media":null}}`))
	if _, err := GetAnimeDataByID(5, "tok"); err == nil || err.Error() != "invalid response format: Media field missing" {
		t.Fatalf("err = %v", err)
	}
}

package internal

import (
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// anilistEndpoint is a variable only so tests can point it at a local server.
var anilistEndpoint = "https://graphql.anilist.co"

// aniListAttempts is how many times one request is sent while AniList keeps
// answering 429. The last 429 is returned to the caller as an error.
const aniListAttempts = 5

// aniListSleep waits out a 429. Tests swap it so a retry costs nothing.
var aniListSleep = time.Sleep

// The shapes below mirror the GraphQL selections. Fields a query does not ask
// for simply stay zero.

type aniListTitle struct {
	Romaji  string `json:"romaji"`
	English string `json:"english"`
	Native  string `json:"native"`
}

func (t aniListTitle) animeTitle() AnimeTitle {
	return AnimeTitle{Romaji: t.Romaji, English: t.English, Japanese: t.Native}
}

type aniListMedia struct {
	ID         int          `json:"id"`
	IDMal      int          `json:"idMal"`
	IsAdult    bool         `json:"isAdult"`
	Episodes   int          `json:"episodes"`
	Duration   int          `json:"duration"`
	Format     string       `json:"format"`
	Status     string       `json:"status"`
	SiteURL    string       `json:"siteUrl"`
	Title      aniListTitle `json:"title"`
	CoverImage struct {
		Large string `json:"large"`
	} `json:"coverImage"`
	NextAiringEpisode *struct {
		Episode         int `json:"episode"`
		TimeUntilAiring int `json:"timeUntilAiring"`
	} `json:"nextAiringEpisode"`
}

type aniListMediaResponse struct {
	Data *struct {
		Media *aniListMedia `json:"Media"`
	} `json:"data"`
}

const aniListTitleFields = `title { romaji english native }`

// mediaDisplayTitle names a show for a list row: English when that is the
// configured language, else the first title it has, else its AniList ID.
func mediaDisplayTitle(media Media, config *Config) string {
	names := media.Title
	if names.English != "" && useEnglishAnimeNames(config) {
		return names.English
	}
	fallback := "Unknown Anime"
	if id := media.ID; id != 0 {
		fallback = strconv.Itoa(id)
	}
	return cmp.Or(names.Romaji, names.English, names.Japanese, fallback)
}

func aniListHTTPClient() *http.Client {
	if sharedHTTPClient != nil {
		return sharedHTTPClient
	}
	return &http.Client{Timeout: 15 * time.Second}
}

func aniListRetryDelay(resp *http.Response, attempt int) time.Duration {
	if resp != nil {
		seconds, err := strconv.Atoi(strings.TrimSpace(resp.Header.Get("Retry-After")))
		if err == nil && seconds > 0 {
			return time.Duration(seconds) * time.Second
		}
	}
	return time.Duration(attempt+1) * 2 * time.Second
}

// statusError builds the error for a non-200 answer. The two wordings are
// kept apart because callers look for "status 429" in the general one.
type statusError func(code int, body []byte) error

func requestStatusError(code int, body []byte) error {
	return fmt.Errorf("failed with status %d: %s", code, body)
}

// postAniList sends one GraphQL body and returns the raw answer. The token is
// swapped for the stored AniList one when there is one (the caller may hold
// the MyAnimeList token), and an "invalid token" answer gets one renewal and
// a second try.
func postAniList(url string, body []byte, headers map[string]string, token string, onStatus statusError) ([]byte, error) {
	token = anilistTokenForAPI(nil, token)
	data, err := sendAniList(url, body, headers, token, onStatus)
	if err == nil || token == "" || !isInvalidTokenError(err) {
		return data, err
	}
	renewed, ok, renewErr := tryRenewAniListTokenForAPI(token, "invalid token")
	if renewErr != nil {
		return nil, renewErr
	}
	if !ok {
		return nil, err
	}
	return sendAniList(url, body, headers, renewed, onStatus)
}

// newAniListRequest builds one JSON POST. Extra headers override the
// defaults; a non-empty token is sent as a bearer token on top of them.
func newAniListRequest(endpoint string, body []byte, headers map[string]string, token string) (*http.Request, error) {
	req, buildErr := http.NewRequest(http.MethodPost, endpoint, bytes.NewReader(body))
	if buildErr != nil {
		return nil, fmt.Errorf("failed to create request: %w", buildErr)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	for name, value := range headers {
		req.Header.Set(name, value)
	}
	if token == "" {
		return req, nil
	}
	req.Header.Set("Authorization", "Bearer "+token)
	return req, nil
}

// roundTripAniList sends req and returns the response with its body read
// and closed.
func roundTripAniList(client *http.Client, req *http.Request) (*http.Response, []byte, error) {
	resp, sendErr := client.Do(req)
	if sendErr != nil {
		return nil, nil, fmt.Errorf("failed to send request: %w", sendErr)
	}
	defer resp.Body.Close()
	payload, readErr := io.ReadAll(resp.Body)
	if readErr != nil {
		return nil, nil, fmt.Errorf("failed to read response body: %w", readErr)
	}
	return resp, payload, nil
}

// sendAniList retries only on 429; any other failure is returned at once.
func sendAniList(endpoint string, body []byte, headers map[string]string, token string, onStatus statusError) ([]byte, error) {
	client := aniListHTTPClient()
	for attempt := 1; ; attempt++ {
		req, buildErr := newAniListRequest(endpoint, body, headers, token)
		if buildErr != nil {
			return nil, buildErr
		}
		resp, payload, tripErr := roundTripAniList(client, req)
		if tripErr != nil {
			return nil, tripErr
		}

		switch {
		case resp.StatusCode == http.StatusTooManyRequests && attempt < aniListAttempts:
			aniListSleep(aniListRetryDelay(resp, attempt-1))
		case resp.StatusCode != http.StatusOK:
			return nil, onStatus(resp.StatusCode, payload)
		default:
			if gqlErr := graphQLErrors(payload); gqlErr != nil {
				return nil, gqlErr
			}
			return payload, nil
		}
	}
}

// graphQLErrors reports the "errors" member of a 200 answer. AniList sends
// an expired token this way too, which is what triggers the renewal above.
// A body that is not JSON is left for the caller's decode to reject.
func graphQLErrors(data []byte) error {
	var envelope map[string]json.RawMessage
	if json.Unmarshal(data, &envelope) != nil {
		return nil
	}
	raw, ok := envelope["errors"]
	if !ok {
		return nil
	}
	var compact bytes.Buffer
	if json.Compact(&compact, raw) != nil {
		compact.Write(raw)
	}
	return fmt.Errorf("graphql errors: %s", strings.TrimSpace(compact.String()))
}

// splitBearer pulls a bearer token out of caller-supplied headers so it goes
// through the same token resolution as everything else.
func splitBearer(headers map[string]string) (map[string]string, string) {
	rest := make(map[string]string, len(headers))
	token := ""
	for key, value := range headers {
		if key == "Authorization" && strings.HasPrefix(value, "Bearer ") {
			token = strings.TrimPrefix(value, "Bearer ")
			continue
		}
		rest[key] = value
	}
	return rest, token
}

// graphQLRequest is the body of every AniList call.
type graphQLRequest struct {
	Query     string                 `json:"query"`
	Variables map[string]interface{} `json:"variables"`
}

func encodeGraphQL(query string, variables map[string]interface{}) ([]byte, error) {
	encoded, marshalErr := json.Marshal(graphQLRequest{Query: query, Variables: variables})
	if marshalErr != nil {
		return nil, fmt.Errorf("failed to marshal request body: %w", marshalErr)
	}
	return encoded, nil
}

// decodeAniListStrict unmarshals an answer, wrapping any failure the same
// way every caller reports it.
func decodeAniListStrict(payload []byte, out interface{}) error {
	if decodeErr := json.Unmarshal(payload, out); decodeErr != nil {
		return fmt.Errorf("failed to unmarshal response: %w", decodeErr)
	}
	return nil
}

// makePostRequest is the untyped entry point other files use. New code here
// decodes into structs through aniListQuery instead.
func makePostRequest(endpoint, query string, variables map[string]interface{}, headers map[string]string) (map[string]interface{}, error) {
	body, encodeErr := encodeGraphQL(query, variables)
	if encodeErr != nil {
		return nil, encodeErr
	}
	rest, bearer := splitBearer(headers)
	payload, postErr := postAniList(endpoint, body, rest, bearer, requestStatusError)
	if postErr != nil {
		return nil, postErr
	}
	var decoded map[string]interface{}
	if decodeErr := decodeAniListStrict(payload, &decoded); decodeErr != nil {
		return nil, decodeErr
	}
	return decoded, nil
}

// aniListQuery runs one query against AniList and decodes the answer into out.
func aniListQuery(query string, variables map[string]interface{}, token string, out interface{}) error {
	body, err := encodeGraphQL(query, variables)
	if err != nil {
		return err
	}
	data, err := postAniList(anilistEndpoint, body, nil, token, requestStatusError)
	if err != nil {
		return err
	}
	if out == nil {
		return nil
	}
	return decodeAniList(data, out)
}

// decodeAniList is lenient about a field of the wrong type: the rest of the
// answer is still used and that field stays zero, which is how the old
// map-walking code behaved.
func decodeAniList(data []byte, out interface{}) error {
	err := json.Unmarshal(data, out)
	var typeErr *json.UnmarshalTypeError
	if err != nil && !errors.As(err, &typeErr) {
		return fmt.Errorf("failed to unmarshal response: %w", err)
	}
	return nil
}

// add files an entry under its status. An unknown status is dropped.
func (list *AnimeList) add(entry Entry) {
	switch entry.Status {
	case "CURRENT":
		list.Watching = append(list.Watching, entry)
	case "COMPLETED":
		list.Completed = append(list.Completed, entry)
	case "PAUSED":
		list.Paused = append(list.Paused, entry)
	case "DROPPED":
		list.Dropped = append(list.Dropped, entry)
	case "PLANNING":
		list.Planning = append(list.Planning, entry)
	case "REPEATING":
		list.Rewatching = append(list.Rewatching, entry)
	}
}

// mediaShapeError checks the two levels every single-Media answer must have.
func mediaShapeError(hasData, hasMedia bool) error {
	switch {
	case !hasData:
		return errors.New("invalid response format: data field missing")
	case !hasMedia:
		return errors.New("invalid response format: Media field missing")
	}
	return nil
}

const aniListAnimeDetailsQuery = `query ($id: Int) {
	Media(id: $id, type: ANIME) {
		id idMal isAdult episodes duration status
		` + aniListTitleFields + `
		coverImage { large }
		nextAiringEpisode { episode }
	}
}`

// GetAnimeDataByID fetches the details of one show that the player needs
// before the list entry, if any, is known.
func GetAnimeDataByID(mediaID int, token string) (Anime, error) {
	var answer aniListMediaResponse
	if queryErr := aniListQuery(aniListAnimeDetailsQuery, map[string]interface{}{"id": mediaID}, token, &answer); queryErr != nil {
		return Anime{}, fmt.Errorf("failed to get anime data: %w", queryErr)
	}
	if shapeErr := mediaShapeError(answer.Data != nil, answer.Data != nil && answer.Data.Media != nil); shapeErr != nil {
		return Anime{}, shapeErr
	}

	media := answer.Data.Media
	details := Anime{
		AnilistId:     mediaID,
		MalId:         media.IDMal,
		IsAdult:       media.IsAdult,
		TotalEpisodes: media.Episodes,
		Title:         media.Title.animeTitle(),
		CoverImage:    media.CoverImage.Large,
		// A show with a next episode scheduled is airing whatever its status says.
		IsAiring: media.Status == "RELEASING" || media.NextAiringEpisode != nil,
	}
	details.Ep.Duration = media.Duration * 60
	return details, nil
}

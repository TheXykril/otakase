package internal

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
)

const myAnimeListAPIBaseURL = "https://api.myanimelist.net/v2"

func myAnimeListFile(storagePath, name string) string {
	return filepath.Join(os.ExpandEnv(storagePath), name)
}

// myAnimeListRequest calls the MyAnimeList API. requestURL is a path under the
// API base or, for paging links, a full URL. form goes in the query for GET
// and in the body otherwise. A rejected token is renewed and the request sent
// once more.
func myAnimeListRequest(config *Config, method, requestURL string, form url.Values, out interface{}) error {
	accessToken, err := GetMyAnimeListAccessToken(config)
	if err != nil {
		return err
	}

	// A REST API answering a redirect is telling us the request failed, not
	// where to send it again. MyAnimeList redirects a rate-limited write to
	// /error.json, which never responds; following that turned a throttling
	// response into a minute-long hang and a failed launch. Surface the redirect
	// as the error it is.
	client := *sharedHTTPClient
	client.CheckRedirect = func(req *http.Request, via []*http.Request) error {
		return http.ErrUseLastResponse
	}

	resp, body, err := sendMyAnimeListRequest(&client, method, requestURL, form, accessToken)
	if err != nil {
		return err
	}
	if isInvalidTokenResponse(resp.StatusCode, body) {
		tokenPath := myAnimeListTokenPath(config)
		stored, err := loadToken(tokenPath)
		if err != nil {
			Log(fmt.Sprintf("Failed to load MyAnimeList token after unauthorized response, starting login: %v", err))
		}
		if accessToken, err = renewMyAnimeListAccessToken(config, tokenPath, stored, "unauthorized API response"); err != nil {
			return err
		}
		if resp, body, err = sendMyAnimeListRequest(&client, method, requestURL, form, accessToken); err != nil {
			return err
		}
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		detail := strings.TrimSpace(string(body))
		if location := resp.Header.Get("Location"); location != "" {
			// A redirect body is usually empty, and the destination is the
			// only useful part: MyAnimeList sends rate-limited writes to
			// /error.json.
			detail = "redirected to " + location
		}
		if detail == "" {
			detail = resp.Status
		}
		// The status code was missing entirely, so a throttled write
		// reported only an empty body and gave nothing to diagnose.
		return fmt.Errorf("MyAnimeList API %s %s failed with status %d: %s",
			method, requestURL, resp.StatusCode, detail)
	}

	if out == nil {
		return nil
	}
	return json.Unmarshal(body, out)
}

// sendMyAnimeListRequest sends one request and returns the response with its
// body already read.
func sendMyAnimeListRequest(client *http.Client, method, requestURL string, form url.Values, token string) (*http.Response, []byte, error) {
	target := requestURL
	if !strings.HasPrefix(target, "http://") && !strings.HasPrefix(target, "https://") {
		target = myAnimeListAPIBaseURL + requestURL
	}

	var body io.Reader
	if method == http.MethodGet {
		if len(form) > 0 {
			separator := "?"
			if strings.Contains(target, "?") {
				separator = "&"
			}
			target += separator + form.Encode()
		}
	} else if form != nil {
		body = strings.NewReader(form.Encode())
	}

	req, err := http.NewRequest(method, target, body)
	if err != nil {
		return nil, nil, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	if body != nil {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}

	resp, err := client.Do(req)
	if err != nil {
		return nil, nil, err
	}
	data, readErr := io.ReadAll(resp.Body)
	resp.Body.Close()
	return resp, data, readErr
}

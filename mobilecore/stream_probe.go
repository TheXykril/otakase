package mobilecore

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
)

// probeLimit bounds how much of a playlist or video Diagnostics reads.
const probeLimit = 256 << 10

var errEmptyPlaylist = errors.New("video playlist is empty")

// probeStream asks for the start of the video a found copy points at, as the
// player would: the playlist, the first variant and its first segment for
// HLS, the first bytes of a file otherwise. A copy that is found but whose
// video host refuses this device then shows as unavailable in Diagnostics,
// not working.
func probeStream(client *http.Client, s stream) error {
	headers := map[string]string{}
	for k, v := range s.Headers {
		headers[k] = v
	}
	if s.Referrer != "" {
		headers["Referer"] = s.Referrer
	}
	address := s.URL
	signHost, signQuery := "", ""
	if u, err := url.Parse(s.URL); err == nil && s.signed {
		signHost, signQuery = u.Host, u.RawQuery
	}
	// A master playlist names its variants; the variant names segments.
	for range 3 {
		body, err := probeGet(client, address, headers, false)
		if err != nil {
			return err
		}
		if !bytes.HasPrefix(bytes.TrimSpace(body), []byte("#EXTM3U")) {
			return nil
		}
		next, master, err := firstPlaylistEntry(address, body)
		if err != nil {
			return err
		}
		// A signed host wants its token on each address, as the relay
		// playback goes through adds it.
		if u, err := url.Parse(next); err == nil && signQuery != "" && u.Host == signHost && u.RawQuery == "" {
			u.RawQuery = signQuery
			next = u.String()
		}
		address = next
		if !master {
			_, err = probeGet(client, address, headers, true)
			return err
		}
	}
	return nil
}

func probeGet(client *http.Client, address string, headers map[string]string, partial bool) ([]byte, error) {
	req, err := http.NewRequest(http.MethodGet, address, nil)
	if err != nil {
		return nil, err
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	if partial {
		req.Header.Set("Range", "bytes=0-65535")
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return nil, fmt.Errorf("video host answered %d", resp.StatusCode)
	}
	return io.ReadAll(io.LimitReader(resp.Body, probeLimit))
}

// firstPlaylistEntry gives the first variant of a master playlist (master
// true) or the first segment of a media playlist, resolved against base.
func firstPlaylistEntry(base string, body []byte) (string, bool, error) {
	from, err := url.Parse(base)
	if err != nil {
		return "", false, err
	}
	master := bytes.Contains(body, []byte("#EXT-X-STREAM-INF"))
	lines := bufio.NewScanner(bytes.NewReader(body))
	lines.Buffer(make([]byte, 0, 64<<10), probeLimit)
	for lines.Scan() {
		line := strings.TrimSpace(lines.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		entry, err := from.Parse(line)
		if err != nil {
			return "", false, err
		}
		return entry.String(), master, nil
	}
	return "", false, errEmptyPlaylist
}

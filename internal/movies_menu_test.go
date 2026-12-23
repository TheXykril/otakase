package internal

import (
	"strings"
	"testing"
)

func TestExperimentalMoviesIsAddedToOldConfigs(t *testing.T) {
	config := map[string]string{"Player": "mpv"}
	added := injectMissingConfigOptions(config)
	found := map[string]bool{}
	for _, key := range added {
		found[key] = true
	}
	if !found["ExperimentalMovies"] || config["ExperimentalMovies"] != "false" {
		t.Errorf("ExperimentalMovies not added as false: %v", added)
	}
	if found["MovieSite"] {
		t.Errorf("MovieSite is retired but was added: %v", added)
	}
}

// A movie host's link has no extension; marked as a file, it is copied as
// one rather than read as HLS.
func TestMovieDownloadIsAWholeFile(t *testing.T) {
	job := ffmpegJob{Stream: "https://streamtape.com/get_video?id=x&stream=1", Output: "/dl/a.mkv", File: true}
	args := strings.Join(job.args(), " ")
	if strings.Contains(args, "aac_adtstoasc") || strings.Contains(args, "allowed_extensions") {
		t.Errorf("treated as HLS: %s", args)
	}
}

// The Trakt code stays on screen until something replaces it under the same
// tag: no expiry, critical urgency.
func TestTraktCodeNotificationStays(t *testing.T) {
	var sent [][]string
	old := notifySendRun
	notifySendRun = func(args []string) (string, error) {
		sent = append(sent, args)
		return "42\n", nil
	}
	defer func() { notifySendRun = old }()

	if err := sendLinuxStickyNotification(notifyTagTrakt, "enter ABC"); err != nil {
		t.Fatal(err)
	}
	if err := sendLinuxNotification(notifyTagTrakt, "", "signed in"); err != nil {
		t.Fatal(err)
	}
	first, second := strings.Join(sent[0], " "), strings.Join(sent[1], " ")
	if !strings.Contains(first, "-t 0") || !strings.Contains(first, "-u critical") {
		t.Errorf("code notification expires: %s", first)
	}
	if !strings.Contains(second, "-r 42") || strings.Contains(second, "critical") {
		t.Errorf("result does not replace it: %s", second)
	}
}

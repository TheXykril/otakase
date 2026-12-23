package internal

import (
	"errors"
	"net/http"
	"reflect"
	"slices"
	"testing"
	"time"
)

func TestNormalizeRemoteTrackerAliases(t *testing.T) {
	t.Parallel()

	aliases := map[string][]string{
		TrackingRemoteNone:        {"", "none", "off", "local"},
		TrackingRemoteAniList:     {"anilist", "ani-list"},
		TrackingRemoteMyAnimeList: {"mal", "myanimelist", "my-anime-list", "my_anime_list"},
		TrackingRemoteBoth:        {"both", "anilist,myanimelist"},
		"":                        {"not-a-provider"},
	}
	for want, spellings := range aliases {
		for _, spelling := range spellings {
			if got := canonicalTrackerName(spelling); got != want {
				t.Errorf("canonicalTrackerName(%q) = %q, want %q", spelling, got, want)
			}
		}
	}
}

func TestNormalizeTrackingConfig(t *testing.T) {
	t.Parallel()

	t.Run("local history stays on without a remote", func(t *testing.T) {
		cfg := &Config{TrackingRemote: "none", TrackingConfigured: true}
		normalizeTrackingConfig(cfg)
		if !cfg.TrackingLocal {
			t.Error("local history left off")
		}
		if cfg.TrackingRemote != TrackingRemoteNone {
			t.Errorf("remote became %q", cfg.TrackingRemote)
		}
	})

	t.Run("unknown remote goes back through setup", func(t *testing.T) {
		cfg := &Config{TrackingLocal: true, TrackingRemote: "totally-invalid", TrackingConfigured: true}
		normalizeTrackingConfig(cfg)
		if cfg.TrackingConfigured {
			t.Error("still marked configured")
		}
		if cfg.TrackingRemote != TrackingRemoteAniList {
			t.Errorf("remote = %q, want the AniList default", cfg.TrackingRemote)
		}
		if !cfg.TrackingLocal {
			t.Error("local history switched off")
		}
	})
}

func TestTrackingCategoryEnabled(t *testing.T) {
	t.Parallel()

	local := &Config{TrackingRemote: TrackingRemoteNone}
	remote := &Config{TrackingRemote: TrackingRemoteAniList}
	for _, key := range []string{"UPDATE", "PLANNING", "SURPRISE"} {
		if trackingCategoryEnabled(local, key) {
			t.Errorf("%s offered with local tracking", key)
		}
		if !trackingCategoryEnabled(remote, key) {
			t.Errorf("%s hidden with AniList", key)
		}
	}
	if !trackingCategoryEnabled(local, "STATS") || !trackingCategoryEnabled(local, "CURRENT") {
		t.Error("stats and history-backed entries should always be there")
	}
	if trackingCategoryEnabled(remote, "MOVIES") || !trackingCategoryEnabled(&Config{ExperimentalMovies: true}, "MOVIES") {
		t.Error("movies should follow the experimental switch only")
	}
}

func TestMergeAnimeEntriesPrefersNewestRemoteUpdate(t *testing.T) {
	t.Parallel()

	at := func(hour int) time.Time { return time.Date(2026, 5, 17, hour, 0, 0, 0, time.UTC) }
	earlier := Entry{Media: Media{ID: 1, MalID: 101}, Status: "CURRENT", Progress: 3, UpdatedAt: at(10)}
	later := Entry{Media: Media{ID: 1, MalID: 101}, Status: "COMPLETED", Progress: 12, UpdatedAt: at(12)}

	for _, pair := range [][2]Entry{{earlier, later}, {later, earlier}} {
		got := mergeAnimeEntries(pair[0], pair[1])
		if got.Status != "COMPLETED" || got.Progress != 12 {
			t.Errorf("the later update should win in either order, got %+v", got)
		}
	}
}

func TestMergeAnimeEntriesWithoutTimesPrefersTheEntryFurtherAlong(t *testing.T) {
	t.Parallel()

	entry := func(progress int, stamped bool) Entry {
		e := Entry{Media: Media{ID: 1}, Status: "CURRENT", Progress: progress}
		if stamped {
			e.UpdatedAt = time.Now()
		}
		return e
	}
	cases := []struct {
		name               string
		existing, incoming Entry
		want               int
	}{
		{"a time beats no time", entry(9, false), entry(1, true), 1},
		{"tie goes further along", entry(2, false), entry(5, false), 5},
		{"identical", entry(5, false), entry(5, false), 5},
	}
	for _, tc := range cases {
		if got := mergeAnimeEntries(tc.existing, tc.incoming).Progress; got != tc.want {
			t.Errorf("%s: progress %d, want %d", tc.name, got, tc.want)
		}
	}
}

func TestMergeEntryMetadataKeepsTheScheduleAndAdultFlag(t *testing.T) {
	t.Parallel()

	schedule := &NextAiringEpisodeInfo{Episode: 5}
	fromMAL := Entry{Media: Media{ID: 4, Title: AnimeTitle{Romaji: "Show"}}, Status: "CURRENT", Progress: 4}
	fromAniList := Entry{
		ListID: 99, Repeat: 1, CoverImage: "cover",
		Media: Media{ID: 4, MalID: 400, IsAdult: true, NextAiringEpisode: schedule, Title: AnimeTitle{Romaji: "Other", English: "Show EN"}},
	}

	got := mergeEntryMetadata(fromMAL, fromAniList)
	switch {
	case got.Media.NextAiringEpisode != schedule:
		t.Error("airing schedule lost")
	case !got.Media.IsAdult:
		t.Error("adult flag lost")
	case got.Media.Title.Romaji != "Show" || got.Media.Title.English != "Show EN":
		t.Errorf("titles = %+v", got.Media.Title)
	case got.ListID != 99 || got.Media.MalID != 400 || got.Repeat != 1 || got.CoverImage != "cover":
		t.Errorf("missing fields not filled: %+v", got)
	case got.Progress != 4 || got.Status != "CURRENT":
		t.Errorf("list state should stay the preferred entry's: %+v", got)
	}
}

func TestSortedMediaIDs(t *testing.T) {
	t.Parallel()

	a := map[int]Entry{5: {}, 1: {}}
	b := map[int]Entry{3: {}, 5: {}}
	if got := sortedMediaIDs(a, b); !slices.Equal(got, []int{1, 3, 5}) {
		t.Errorf("sortedMediaIDs = %v", got)
	}
	if got := sortedMediaIDs(); len(got) != 0 {
		t.Errorf("no indexes gave %v", got)
	}
}

func TestRemoteSyncPreviewSummary(t *testing.T) {
	t.Parallel()

	preview := remoteSyncPreview{Action: "Merge", AniListEntries: 3, MyAnimeListEntries: 2, Writes: 4}
	want := []string{"Merge: AniList 3, MyAnimeList 2.", "This will write 4 entries."}
	if got := preview.summary(); !slices.Equal(got, want) {
		t.Errorf("summary = %q", got)
	}

	preview.Deletes, preview.MissingMALIDs = 2, 1
	want = []string{
		"Merge: AniList 3, MyAnimeList 2.",
		"This will write 4 entries and delete 2 entries.",
		"1 entries need a MyAnimeList ID lookup.",
	}
	if got := preview.summary(); !slices.Equal(got, want) {
		t.Errorf("summary = %q", got)
	}
}

func TestMyAnimeListEntryWrites(t *testing.T) {
	t.Parallel()

	started := FuzzyDate{Year: 2025, Month: 1, Day: 2}
	finished := FuzzyDate{Year: 2025, Month: 3, Day: 4}

	t.Run("rewatched completion sends the count on its own", func(t *testing.T) {
		writes := myAnimeListEntryWrites(Entry{
			Status: "COMPLETED", Progress: 12, Score: 7.5, Repeat: 2,
			StartedAt: started, CompletedAt: finished,
		})
		want := []map[string]string{
			{
				"status":               "completed",
				"num_watched_episodes": "12",
				"score":                "8",
				"start_date":           "2025-01-02",
				"finish_date":          "2025-03-04",
			},
			{"num_times_rewatched": "2"},
		}
		if !reflect.DeepEqual(writes, want) {
			t.Errorf("writes = %v\nwant     %v", writes, want)
		}
	})

	t.Run("rewatch in progress is watching again", func(t *testing.T) {
		writes := myAnimeListEntryWrites(Entry{Status: "REPEATING", Progress: 3, Repeat: 1})
		if len(writes) != 1 {
			t.Fatalf("got %d writes, want one", len(writes))
		}
		fields := writes[0]
		if fields["status"] != "watching" || fields["is_rewatching"] != "true" || fields["num_times_rewatched"] != "1" {
			t.Errorf("fields = %v", fields)
		}
	})

	t.Run("ordinary entry is not a rewatch", func(t *testing.T) {
		writes := myAnimeListEntryWrites(Entry{Status: "CURRENT", Progress: 4})
		if len(writes) != 1 || writes[0]["is_rewatching"] != "false" || writes[0]["num_times_rewatched"] != "0" {
			t.Errorf("writes = %v", writes)
		}
	})
}

// recordedWrite returns a trackerWrite that logs each step it is asked for.
func recordedWrite(steps *[]string, aniListErr, malIDErr, myAnimeListErr error) trackerWrite {
	return trackerWrite{
		aniList: func() error {
			*steps = append(*steps, "anilist")
			return aniListErr
		},
		malID: func() (int, error) {
			*steps = append(*steps, "lookup")
			return 77, malIDErr
		},
		myAnimeList: func(malID int) error {
			*steps = append(*steps, "myanimelist")
			if malID != 77 {
				return errors.New("wrong MyAnimeList ID")
			}
			return myAnimeListErr
		},
	}
}

func TestWriteTrackersFollowsTheConfiguredTracker(t *testing.T) {
	t.Parallel()

	for _, c := range []struct {
		name   string
		config *Config
		anime  *Anime
		want   []string
	}{
		{"local", &Config{TrackingRemote: TrackingRemoteNone}, nil, nil},
		{"anilist", &Config{TrackingRemote: TrackingRemoteAniList}, nil, []string{"anilist"}},
		{"myanimelist", &Config{TrackingRemote: TrackingRemoteMyAnimeList}, nil, []string{"lookup", "myanimelist"}},
		{"both", &Config{TrackingRemote: TrackingRemoteBoth}, nil, []string{"anilist", "lookup", "myanimelist"}},
		{"skipped for this session", &Config{TrackingRemote: TrackingRemoteBoth}, &Anime{SkipRemoteSync: true}, nil},
	} {
		var steps []string
		if err := writeTrackers(c.config, c.anime, recordedWrite(&steps, nil, nil, nil)); err != nil {
			t.Errorf("%s: %v", c.name, err)
		}
		if !reflect.DeepEqual(steps, c.want) {
			t.Errorf("%s: steps = %v, want %v", c.name, steps, c.want)
		}
	}
}

func TestWriteTrackersWithBothReportsTheAniListErrorFirst(t *testing.T) {
	t.Parallel()

	both := &Config{TrackingRemote: TrackingRemoteBoth}
	aniListDown := errors.New("anilist down")
	noMapping := errors.New("no mapping")
	malDown := errors.New("myanimelist down")

	for _, c := range []struct {
		name                         string
		aniList, lookup, myAnimeList error
		want                         error
		steps                        []string
	}{
		{"AniList fails, MyAnimeList still written", aniListDown, nil, nil, aniListDown, []string{"anilist", "lookup", "myanimelist"}},
		{"both fail", aniListDown, nil, malDown, aniListDown, []string{"anilist", "lookup", "myanimelist"}},
		{"lookup fails", nil, noMapping, nil, noMapping, []string{"anilist", "lookup"}},
		{"AniList and lookup fail", aniListDown, noMapping, nil, aniListDown, []string{"anilist", "lookup"}},
		{"MyAnimeList fails", nil, nil, malDown, malDown, []string{"anilist", "lookup", "myanimelist"}},
	} {
		var steps []string
		err := writeTrackers(both, nil, recordedWrite(&steps, c.aniList, c.lookup, c.myAnimeList))
		if !errors.Is(err, c.want) {
			t.Errorf("%s: err = %v, want %v", c.name, err, c.want)
		}
		if !reflect.DeepEqual(steps, c.steps) {
			t.Errorf("%s: steps = %v, want %v", c.name, steps, c.steps)
		}
	}
}

func TestLoadTokenForConfiguredTracking(t *testing.T) {
	routeHTTPTo(t, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request to %s%s", r.Host, r.URL.Path)
	})
	previousUser := GetGlobalUser()
	SetGlobalUser(nil)
	t.Cleanup(func() { SetGlobalUser(previousUser) })

	malToken := &OAuthToken{AccessToken: "mal-access", RefreshToken: "r", ExpiresAt: time.Now().Add(time.Hour)}
	withAniList := myAnimeListTestConfig(t, malToken)
	writeAnilistTokenFileForTest(t, withAniList.StoragePath, "anilist-access")
	withoutAniList := myAnimeListTestConfig(t, malToken)

	for _, c := range []struct {
		name   string
		config *Config
		remote string
		want   string
	}{
		{"anilist", withAniList, TrackingRemoteAniList, "anilist-access"},
		{"myanimelist", withAniList, TrackingRemoteMyAnimeList, "mal-access"},
		{"both prefers AniList", withAniList, TrackingRemoteBoth, "anilist-access"},
		{"both without an AniList token", withoutAniList, TrackingRemoteBoth, "mal-access"},
		{"local", withAniList, TrackingRemoteNone, ""},
	} {
		config := *c.config
		config.TrackingRemote = c.remote
		user := &User{Token: "stale"}
		if err := LoadTokenForConfiguredTracking(&config, user); err != nil {
			t.Errorf("%s: %v", c.name, err)
			continue
		}
		if user.Token != c.want {
			t.Errorf("%s: token = %q, want %q", c.name, user.Token, c.want)
		}
	}

	aniListOnly := *withoutAniList
	aniListOnly.TrackingRemote = TrackingRemoteAniList
	user := &User{Token: "kept"}
	if err := LoadTokenForConfiguredTracking(&aniListOnly, user); err == nil || user.Token != "kept" {
		t.Errorf("a missing AniList token should fail and leave the token alone, got err %v, token %q", err, user.Token)
	}
}

func TestRemoteTrackingDisplayName(t *testing.T) {
	t.Parallel()

	for remote, want := range map[string]string{
		TrackingRemoteAniList:     "AniList",
		TrackingRemoteMyAnimeList: "MyAnimeList",
		TrackingRemoteBoth:        "AniList + MyAnimeList",
		TrackingRemoteNone:        "remote tracking",
	} {
		if got := RemoteTrackingDisplayName(&Config{TrackingRemote: remote}); got != want {
			t.Errorf("%q: got %q, want %q", remote, got, want)
		}
	}
}

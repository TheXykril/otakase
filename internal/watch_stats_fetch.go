package internal

import (
	"encoding/json"
	"fmt"
	"time"
)

// statsActivityPageCap bounds the paging. Fifty activities a page and ten
// pages is five hundred updates in ninety days -- more than daily watching
// produces -- and stops a runaway feed from spending the rate limit.
const (
	statsActivityPerPage = 50
	statsActivityPageCap = 10
)

const aniListStatsQuery = `
query {
	Viewer {
		id
		statistics {
			anime {
				count
				episodesWatched
				minutesWatched
				meanScore
				genres(limit: 3, sort: COUNT_DESC) { genre count }
				formats(limit: 3, sort: COUNT_DESC) { format count }
				statuses(sort: COUNT_DESC) { status count }
			}
		}
	}
}`

const aniListStatsActivityQuery = `
query ($userId: Int, $since: Int, $page: Int, $perPage: Int) {
	Page(page: $page, perPage: $perPage) {
		pageInfo { hasNextPage }
		activities(userId: $userId, type: ANIME_LIST, createdAt_greater: $since, sort: ID_DESC) {
			... on ListActivity {
				createdAt
				status
				progress
				media {
					id
					duration
					title { romaji english native }
				}
			}
		}
	}
}`

type aniListStatsResponse struct {
	Data struct {
		Viewer struct {
			ID         int `json:"id"`
			Statistics struct {
				Anime struct {
					Count           int     `json:"count"`
					EpisodesWatched int     `json:"episodesWatched"`
					MinutesWatched  int     `json:"minutesWatched"`
					MeanScore       float64 `json:"meanScore"`
					Genres          []struct {
						Genre string `json:"genre"`
						Count int    `json:"count"`
					} `json:"genres"`
					Formats []struct {
						Format string `json:"format"`
						Count  int    `json:"count"`
					} `json:"formats"`
					Statuses []struct {
						Status string `json:"status"`
						Count  int    `json:"count"`
					} `json:"statuses"`
				} `json:"anime"`
			} `json:"statistics"`
		} `json:"Viewer"`
	} `json:"data"`
}

type aniListStatsActivityResponse struct {
	Data struct {
		Page struct {
			PageInfo struct {
				HasNextPage bool `json:"hasNextPage"`
			} `json:"pageInfo"`
			Activities []struct {
				CreatedAt int64  `json:"createdAt"`
				Status    string `json:"status"`
				// progress is a string on AniList: "5", or "3 - 5" for a run of
				// updates folded into one activity.
				Progress *string `json:"progress"`
				Media    *struct {
					ID       int `json:"id"`
					Duration int `json:"duration"`
					Title    struct {
						Romaji  string `json:"romaji"`
						English string `json:"english"`
						Native  string `json:"native"`
					} `json:"title"`
				} `json:"media"`
			} `json:"activities"`
		} `json:"Page"`
	} `json:"data"`
}

// aniListStatsRequest runs one query and decodes it. makePostRequest already
// renews an expired token and backs off on a 429, so this only reshapes the
// answer.
func aniListStatsRequest(token, query string, variables map[string]interface{}, out interface{}) error {
	headers := map[string]string{"Content-Type": "application/json"}
	if token != "" {
		headers["Authorization"] = "Bearer " + token
	}
	response, err := makePostRequest("https://graphql.anilist.co", query, variables, headers)
	if err != nil {
		return err
	}
	raw, err := json.Marshal(response)
	if err != nil {
		return err
	}
	return json.Unmarshal(raw, out)
}

func fetchAniListWatchStats(config *Config, now time.Time) (watchStats, error) {
	token, err := GetTokenFromFile(anilistTokenPath(config))
	if err != nil {
		return watchStats{}, fmt.Errorf("no AniList sign-in: %w", err)
	}

	var totals aniListStatsResponse
	if err := aniListStatsRequest(token, aniListStatsQuery, nil, &totals); err != nil {
		return watchStats{}, err
	}
	viewer := totals.Data.Viewer
	anime := viewer.Statistics.Anime

	summary := &aniListStatsTotals{
		Count:           anime.Count,
		EpisodesWatched: anime.EpisodesWatched,
		MinutesWatched:  anime.MinutesWatched,
		MeanScore:       anime.MeanScore,
	}
	for _, genre := range anime.Genres {
		summary.Genres = append(summary.Genres, statCount{Name: genre.Genre, Count: genre.Count})
	}
	for _, format := range anime.Formats {
		summary.Formats = append(summary.Formats, statCount{Name: format.Format, Count: format.Count})
	}
	for _, status := range anime.Statuses {
		summary.Statuses = append(summary.Statuses, statCount{Name: status.Status, Count: status.Count})
	}

	stats := watchStats{AniList: summary}
	if viewer.ID == 0 {
		Log("Stats: AniList did not say which user this is, so there is no recent history")
		return stats, nil
	}

	since := now.AddDate(0, 0, -statsHistoryDays).Unix()
	for page := 1; ; page++ {
		if page > statsActivityPageCap {
			Log("Stats: recent history cut short at the page cap")
			break
		}
		var activities aniListStatsActivityResponse
		err := aniListStatsRequest(token, aniListStatsActivityQuery, map[string]interface{}{
			"userId":  viewer.ID,
			"since":   since,
			"page":    page,
			"perPage": statsActivityPerPage,
		}, &activities)
		if err != nil {
			// The totals already arrived and are right, so the film goes on
			// with the history that did come.
			Log(fmt.Sprintf("Stats: activity page %d failed: %v", page, err))
			break
		}

		for _, item := range activities.Data.Page.Activities {
			// Fragments that are not a ListActivity decode as empty objects.
			if item.CreatedAt == 0 || item.Media == nil {
				continue
			}
			progress := ""
			if item.Progress != nil {
				progress = *item.Progress
			}
			media := Media{ID: item.Media.ID, Title: AnimeTitle{
				Romaji:   item.Media.Title.Romaji,
				English:  item.Media.Title.English,
				Japanese: item.Media.Title.Native,
			}}
			stats.Activities = append(stats.Activities, statsActivity{
				At:       time.Unix(item.CreatedAt, 0),
				MediaID:  item.Media.ID,
				Title:    mediaDisplayTitle(media, config),
				Episodes: statsActivityEpisodes(item.Status, progress),
			})
		}
		if !activities.Data.Page.PageInfo.HasNextPage {
			break
		}
	}
	Log(fmt.Sprintf("Stats: AniList totals and %d activities in the last %d days", len(stats.Activities), statsHistoryDays))
	return stats, nil
}

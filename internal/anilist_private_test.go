package internal

import (
	"testing"
)

func TestParseAnimeListReadsPrivateFlag(t *testing.T) {
	data := map[string]interface{}{"data": map[string]interface{}{"MediaListCollection": map[string]interface{}{
		"lists": []interface{}{map[string]interface{}{
			"name": "Watching",
			"entries": []interface{}{
				map[string]interface{}{"id": float64(1), "status": "CURRENT", "private": true,
					"media": map[string]interface{}{"id": float64(10), "idMal": float64(100)}},
				map[string]interface{}{"id": float64(2), "status": "CURRENT",
					"media": map[string]interface{}{"id": float64(20), "idMal": float64(200)}},
			},
		}},
	}}}
	list := ParseAnimeList(data)
	if len(list.Watching) != 2 || !list.Watching[0].Private || list.Watching[1].Private {
		t.Fatalf("parsed = %+v, want first private, second not", list.Watching)
	}
}

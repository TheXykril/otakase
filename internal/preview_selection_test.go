package internal

import (
	"testing"
)

func TestPreviewSelectionSentinels(t *testing.T) {
	rows := []SelectionOption{
		{Key: "a", Label: "Alpha"},
		{Key: "add_new", Label: "Add new anime"},
		{Key: "-2", Label: "Back"},
		{Key: "-1", Label: "Quit"},
	}

	for _, tc := range []struct{ raw, want string }{
		{"1", "add_new"},
		{"2", "-2"},
		{"3", "-1"},
	} {
		got, err := parsePreviewSelectionIndex(tc.raw, rows)
		if err != nil {
			t.Fatalf("%q: %v", tc.raw, err)
		}
		if got.Key != tc.want {
			t.Fatalf("%q: expected %q, got %q", tc.raw, tc.want, got.Key)
		}
	}
}

// Escape closes rofi with no output; an out-of-range index would be a bug in the
// row table. Neither should abort the session -- both mean "go back".
func TestPreviewSelectionTreatsNoChoiceAsBack(t *testing.T) {
	rows := []SelectionOption{{Key: "a", Label: "Alpha"}}
	for _, raw := range []string{"", "  \n", "9", "-1", "not-a-number"} {
		got, err := parsePreviewSelectionIndex(raw, rows)
		if err != nil {
			t.Fatalf("%q: unexpected error %v", raw, err)
		}
		if got.Key != "-2" {
			t.Fatalf("%q: expected Back, got %+v", raw, got)
		}
	}
}

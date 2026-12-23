package providers

import "testing"

func TestNormalizeTranslationType(t *testing.T) {
	for mode, want := range map[string]string{"dub": "dub", " DUB ": "dub", "sub": "sub", "": "sub", "raw": "sub"} {
		if got := NormalizeTranslationType(mode); got != want {
			t.Errorf("NormalizeTranslationType(%q) = %q, want %q", mode, got, want)
		}
	}
}

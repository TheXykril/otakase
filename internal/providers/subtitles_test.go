package providers

import "testing"

func TestCanonicalLanguage(t *testing.T) {
	cases := map[string]string{
		"en":                      "english",
		"ENG":                     "english",
		"English":                 "english",
		"English [CC]":            "english",
		"pt-BR":                   "portuguese",
		"Portuguese - Brazilian":  "portuguese",
		"Spanish (Latin America)": "spanish",
		"jpn":                     "japanese",
		"":                        "",
		"Klingon":                 "klingon",
	}
	for input, want := range cases {
		if got := CanonicalLanguage(input); got != want {
			t.Errorf("CanonicalLanguage(%q) = %q, want %q", input, got, want)
		}
	}
}

package samsungtv

import (
	"os"
	"path/filepath"
	"testing"
)

func TestBrokenStoreStartsAnew(t *testing.T) {
	for _, text := range []string{"", "{\"tvs\":", "[]", `{"tvs":{"one":3}}`} {
		folder := t.TempDir()
		if err := os.WriteFile(filepath.Join(folder, "samsung-tv.json"), []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
		s, err := openStore(folder)
		if err != nil {
			t.Fatalf("%q: %v", text, err)
		}
		s.TVs["tv"] = known{Token: "a"}
		if err := s.save(); err != nil {
			t.Fatal(err)
		}
		if again, err := openStore(folder); err != nil || again.TVs["tv"].Token != "a" {
			t.Fatalf("%q: %+v, %v", text, again, err)
		}
	}
}

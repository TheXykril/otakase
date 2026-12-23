package sources

import (
	"net/http"
	"slices"
	"testing"
)

func TestEveryListedSourceIsBuiltUnderItsName(t *testing.T) {
	for _, name := range slices.Concat(General, Adult) {
		source, ok := New(name, http.DefaultClient)
		if !ok {
			t.Errorf("%s is listed but New does not know it", name)
			continue
		}
		if source.Name() != name {
			t.Errorf("%s calls itself %s", name, source.Name())
		}
	}
	if _, ok := New("nothing", http.DefaultClient); ok {
		t.Error("New built a source that does not exist")
	}
}

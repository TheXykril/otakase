package cast

import (
	"context"
	"testing"
)

func TestDiscoveryCarriesOnWhenOneKindPanics(t *testing.T) {
	var where string
	Panicked = func(w string, _ any) { where = w }
	t.Cleanup(func() { Panicked = nil })
	found, err := discoverAll(context.Background(), []backend{
		{kind: KindDLNA, discover: func(context.Context) ([]Device, error) {
			var none map[string]int
			none["x"] = 1 // panics
			return nil, nil
		}},
		{kind: KindKodi, discover: func(context.Context) ([]Device, error) {
			return []Device{{Name: "Living room"}}, nil
		}},
	})
	if err != nil || len(found) != 1 {
		t.Fatalf("found %v, %v", found, err)
	}
	if where == "" {
		t.Fatal("the panic was not reported")
	}
}

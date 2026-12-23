package internal

import (
	"strings"
	"testing"
)

func TestInjectMenuKeysSince(t *testing.T) {
	m := map[string]string{"MenuOrder": "CURRENT,ALL,CONTINUE_LAST,TRACKER"}
	if added := injectMenuKeysSince(m, "26.1.0", "26.1.0"); len(added) != 0 {
		t.Fatalf("same version added %v", added)
	}
	added := injectMenuKeysSince(m, "2.2.2", "26.1.0")
	if strings.Join(added, ",") != "STATS,SURPRISE" {
		t.Fatalf("added %v", added)
	}
	// Placed where the default menu has it: after Cast and after Surprise Me,
	// both missing here, so at the end.
	if m["MenuOrder"] != "CURRENT,ALL,CONTINUE_LAST,TRACKER,STATS,SURPRISE" {
		t.Fatalf("MenuOrder = %q", m["MenuOrder"])
	}
	if again := injectMenuKeysSince(m, "2.2.2", "26.1.0"); len(again) != 0 {
		t.Fatalf("added twice: %v", again)
	}

	// Without its neighbour it goes at the end.
	m = map[string]string{"MenuOrder": "ALL, CURRENT"}
	injectMenuKeysSince(m, "2.2.2", "26.1.0")
	if m["MenuOrder"] != "ALL,CURRENT,STATS,SURPRISE" {
		t.Fatalf("MenuOrder = %q", m["MenuOrder"])
	}

	// No saved MenuOrder means the default, which already has it.
	m = map[string]string{"Player": "mpv"}
	if added := injectMenuKeysSince(m, "2.2.2", "26.1.0"); len(added) != 0 || m["MenuOrder"] != "" {
		t.Fatalf("touched a config without MenuOrder: %v %v", added, m)
	}
}

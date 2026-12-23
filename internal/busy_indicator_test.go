package internal

import (
	"strings"
	"testing"
	"time"
)

func TestBusySpinnerLineShowsSeconds(t *testing.T) {
	if got := busySpinnerLine("Searching", 500*time.Millisecond); strings.Contains(got, "s ") || strings.HasSuffix(got, "0s") {
		t.Errorf("expected no seconds under one second, got %q", got)
	}
	if got := busySpinnerLine("Searching", 3200*time.Millisecond); !strings.HasSuffix(got, "Searching… 3s") {
		t.Errorf("expected seconds, got %q", got)
	}
}

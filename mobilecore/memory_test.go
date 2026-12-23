package mobilecore

import (
	"strings"
	"testing"
)

func TestFreeMemoryAnswers(t *testing.T) {
	out := NewCore().execute(t.Context(), `{"version":1,"operation":"free_memory"}`)
	if !strings.Contains(out, `"freed":true`) {
		t.Fatal(out)
	}
}

package cast

import (
	"strings"
	"testing"
)

func TestBurningWithFontsPointsTheFilterAtThem(t *testing.T) {
	args := strings.Join(BuildBurnArgsWithFonts("http://127.0.0.1:4000/abc", "", "/tmp/s.ass", "/tmp/fonts", "/tmp/out", Encoder{Name: "libx264"}, 0, nil, nil), " ")
	if !strings.Contains(args, "subtitles='/tmp/s.ass':fontsdir='/tmp/fonts'") {
		t.Errorf("burn args %q do not hand the filter the fonts", args)
	}
	without := strings.Join(BuildBurnArgsFrom("http://127.0.0.1:4000/abc", "", "/tmp/s.ass", "/tmp/out", Encoder{Name: "libx264"}, 0, nil, nil), " ")
	if strings.Contains(without, "fontsdir") {
		t.Errorf("burn args with no fonts name a fonts directory: %q", without)
	}
}
